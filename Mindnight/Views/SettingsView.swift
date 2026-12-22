import SwiftUI
import SwiftData
import HealthKit

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var health: HealthKitService

    @State private var shareItems: [Any] = []
    @State private var showShare = false
    @State private var showFolderPicker = false
    @State private var exportRange: ExportRange = .all
    @State private var statusMessage: String?
    @State private var confirmDelete = false

    var body: some View {
        Form {
            Section("Reminders") {
                Toggle("Morning reminder", isOn: $settings.morningReminderEnabled)
                DatePicker("Morning time", selection: morningTime, displayedComponents: .hourAndMinute)
                Toggle("Evening reminder", isOn: $settings.eveningReminderEnabled)
                DatePicker("Evening time", selection: eveningTime, displayedComponents: .hourAndMinute)
                Text("Reminders stay generic. They never mention S or health details.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Privacy") {
                Toggle("Lock with Face ID or passcode", isOn: $settings.lockEnabled)
                Toggle("Show S on the evening check-in", isOn: $settings.showSField)
                Toggle("Include S in export", isOn: $settings.includeSInExport)
                Text("S stays hidden unless you turn it on. Export leaves S out unless you include it here.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Apple Health") {
                Text("Mindnight reads medications, workouts, and daily steps. It does not import sleep or heart rate, and it does not write to Apple Health.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Stepper("Import history: \(settings.importHistoryDays) days", value: $settings.importHistoryDays, in: 7...90)
                Button("Allow workouts and steps") {
                    Task { @MainActor in
                        await requestSampleAccess()
                    }
                }
                Button("Choose medications to share") {
                    settings.healthAccessRequested = true
                    NotificationCenter.default.post(name: .mindnightRequestMedicationAccess, object: nil)
                }
                Button("Import now") {
                    Task { @MainActor in
                        await health.importRecent(into: modelContext, days: settings.importHistoryDays)
                        statusMessage = health.lastImportMessage
                    }
                }
                Text(health.lastImportMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Export") {
                Picker("Manual export range", selection: $exportRange) {
                    ForEach(ExportRange.allCases) { range in
                        Text(range.label).tag(range)
                    }
                }
                Button("Share JSON and CSV") {
                    shareManualExport()
                }
                Text("A range-limited share does not replace a full folder export.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Folder export") {
                Text("Choose a parent folder such as iCloud Drive. Mindnight creates a Midnight folder there and writes health_log.json and health_log.csv inside it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button(settings.folderBookmark == nil ? "Choose folder" : "Choose a different folder") {
                    showFolderPicker = true
                }
                Button("Export full log to folder") {
                    exportToFolder()
                }
                if let last = settings.lastFolderExportAt {
                    Text("Last folder export: \(TimeFormatting.displayDateTime(last))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Data") {
                Button("Delete all Mindnight data", role: .destructive) {
                    confirmDelete = true
                }
            }

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .font(.footnote)
                }
            }
        }
        .navigationTitle("Settings")
        .onChange(of: settings.morningReminderEnabled) { _, _ in refreshReminders() }
        .onChange(of: settings.eveningReminderEnabled) { _, _ in refreshReminders() }
        .onChange(of: settings.morningReminderHour) { _, _ in refreshReminders() }
        .onChange(of: settings.morningReminderMinute) { _, _ in refreshReminders() }
        .onChange(of: settings.eveningReminderHour) { _, _ in refreshReminders() }
        .onChange(of: settings.eveningReminderMinute) { _, _ in refreshReminders() }
        .onChange(of: settings.showSField) { _, shown in
            if !shown { settings.includeSInExport = false }
        }
        .sheet(isPresented: $showShare) {
            ActivityView(items: shareItems)
        }
        .sheet(isPresented: $showFolderPicker) {
            FolderPicker { url in
                showFolderPicker = false
                do {
                    try FolderExportService.storeBookmark(for: url, settings: settings)
                    statusMessage = "Folder saved."
                } catch {
                    statusMessage = "Could not keep access to that folder."
                }
            } onCancel: {
                showFolderPicker = false
            }
        }
        .confirmationDialog("Delete all local Mindnight data?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                try? Persistence.deleteAll(in: modelContext)
                statusMessage = "Local data deleted."
            }
        }
        .task {
            _ = await ReminderService.requestPermission()
            await ReminderService.reschedule(using: settings)
        }
    }

    private var morningTime: Binding<Date> {
        Binding(
            get: { settings.morningReminderDate },
            set: { settings.morningReminderDate = $0 }
        )
    }

    private var eveningTime: Binding<Date> {
        Binding(
            get: { settings.eveningReminderDate },
            set: { settings.eveningReminderDate = $0 }
        )
    }

    private func refreshReminders() {
        Task { @MainActor in
            _ = await ReminderService.requestPermission()
            await ReminderService.reschedule(using: settings)
        }
    }

    private func requestSampleAccess() async {
        do {
            try await health.requestSampleAuthorization()
            settings.healthAccessRequested = true
            await health.importRecent(into: modelContext, days: settings.importHistoryDays)
            statusMessage = health.lastImportMessage
        } catch {
            statusMessage = "Apple Health permission was not completed."
        }
    }

    private func shareManualExport() {
        Task { @MainActor in
            await health.importRecent(into: modelContext, days: settings.importHistoryDays)
            do {
                let range = exportRange.dates()
                let options = ExportOptions(
                    includeS: settings.includeSInExport,
                    startDate: range.start,
                    endDate: range.end,
                    timeZone: .current
                )
                let package = try ExportService.build(from: modelContext, options: options)
                shareItems = try ExportService.writeTemporaryFiles(package)
                settings.lastExportAt = Date()
                showShare = true
            } catch {
                statusMessage = "Export did not finish."
            }
        }
    }

    private func exportToFolder() {
        Task { @MainActor in
            await health.importRecent(into: modelContext, days: settings.importHistoryDays)
            do {
                try FolderExportService.exportFullLog(context: modelContext, settings: settings)
                statusMessage = "Full log written to the chosen folder."
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }
}

enum ExportRange: String, CaseIterable, Identifiable {
    case all
    case days7
    case days14
    case days30

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "All records"
        case .days7: return "Last 7 days"
        case .days14: return "Last 14 days"
        case .days30: return "Last 30 days"
        }
    }

    func dates() -> (start: Date?, end: Date?) {
        let end = Date()
        let calendar = Calendar.current
        switch self {
        case .all:
            return (nil, nil)
        case .days7:
            return (calendar.date(byAdding: .day, value: -7, to: end), end)
        case .days14:
            return (calendar.date(byAdding: .day, value: -14, to: end), end)
        case .days30:
            return (calendar.date(byAdding: .day, value: -30, to: end), end)
        }
    }
}
