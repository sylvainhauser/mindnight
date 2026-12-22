import SwiftUI
import SwiftData
import HealthKit

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var health: HealthKitService
    @Query(sort: \MedicationRecord.updatedAt, order: .reverse) private var medications: [MedicationRecord]

    @State private var shareItems: [Any] = []
    @State private var showShare = false
    @State private var showFolderPicker = false
    @State private var exportRange: ExportRange = .all
    @State private var statusMessage: String?
    @State private var confirmDelete = false
    @State private var isExporting = false
    @State private var customLabelDraft = ""

    var body: some View {
        Form {
            Section("Reminders") {
                Toggle("Morning reminder", isOn: $settings.morningReminderEnabled)
                DatePicker("Morning time", selection: morningTime, displayedComponents: .hourAndMinute)
                Toggle("Evening reminder", isOn: $settings.eveningReminderEnabled)
                DatePicker("Evening time", selection: eveningTime, displayedComponents: .hourAndMinute)
                Text("Reminders stay generic. They never mention the custom label or health details.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Privacy") {
                Toggle("Lock with Face ID or passcode", isOn: $settings.lockEnabled)
            }

            Section("Custom label") {
                TextField("Label name", text: $customLabelDraft)
                    .textInputAutocapitalization(.sentences)
                    .onChange(of: customLabelDraft) { _, value in
                        let capped = CustomLabel.cappedTyping(value)
                        if capped != value {
                            customLabelDraft = capped
                            return
                        }
                        settings.customLabelName = capped
                        if CustomLabel.normalizedName(capped).isEmpty {
                            settings.includeCustomLabelInExport = false
                        }
                    }
                    .onSubmit(commitCustomLabelName)
                Text("Up to \(CustomLabel.maxNameLength) characters. Leave the name empty to hide the field.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Toggle("Show on the evening check-in", isOn: $settings.showCustomLabelField)
                    .disabled(CustomLabel.normalizedName(customLabelDraft).isEmpty)
                Toggle("Include in export", isOn: $settings.includeCustomLabelInExport)
                    .disabled(CustomLabel.normalizedName(customLabelDraft).isEmpty || !settings.showCustomLabelField)
                Text("The custom label stays hidden unless you name it and turn it on. Export leaves it out unless you include it here.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Apple Health") {
                Text("Mindnight reads medications, workouts, daily steps, resting heart rate, HRV (SDNN), workout heart rate, exercise minutes, blood pressure, and sleep analysis when you allow them. It does not write to Apple Health.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Stepper("Import history: \(settings.importHistoryDays) days", value: $settings.importHistoryDays, in: 7...90)
                Button("Allow Health reads") {
                    Task { @MainActor in
                        await requestSampleAccess()
                    }
                }
                Button("Choose medications to share") {
                    Task { @MainActor in
                        settings.healthAccessRequested = true
                        await health.beginMedicationAccessRequest()
                        await health.importRecent(into: modelContext, days: settings.importHistoryDays, settings: settings)
                        statusMessage = health.lastImportMessage
                    }
                }
                Button("Import now") {
                    Task { @MainActor in
                        await health.importRecent(into: modelContext, days: settings.importHistoryDays, settings: settings)
                        statusMessage = health.lastImportMessage
                    }
                }
                Text(health.lastImportMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Medication strength") {
                Text("Confirm milligrams per tablet or count before Mindnight exports computed mg. Suggestions stay unconfirmed until you tap Confirm.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if medications.isEmpty && settings.medicationStrengthMappings.isEmpty {
                    Text("Import medications from Apple Health to set strength mappings.")
                        .foregroundStyle(.secondary)
                }
                ForEach(strengthRows, id: \.conceptIdentifier) { row in
                    MedicationStrengthEditor(row: row) { updated in
                        settings.upsertStrengthMapping(updated)
                    }
                }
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
                .disabled(isExporting)
                Text("A range-limited share does not replace a full folder export. JSON is primary; CSV is the companion.")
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
                .disabled(isExporting)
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
        .onChange(of: settings.showCustomLabelField) { _, shown in
            if !shown { settings.includeCustomLabelInExport = false }
        }
        .onAppear {
            customLabelDraft = settings.customLabelName
            for medication in medications {
                settings.ensureStrengthSuggestion(for: medication)
            }
        }
        .onDisappear(perform: commitCustomLabelName)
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

    private var strengthRows: [MedicationStrengthMapping] {
        var rows = settings.medicationStrengthMappings
        for medication in medications {
            if !rows.contains(where: { $0.conceptIdentifier == medication.conceptIdentifier }) {
                if let suggestion = MedicationStrengthSuggestions.artigeSuggestion(
                    conceptIdentifier: medication.conceptIdentifier,
                    displayName: medication.displayName,
                    nickname: medication.nickname
                ) {
                    rows.append(suggestion)
                } else {
                    let label = MedicationNaming.preferredLabel(
                        displayName: medication.displayName,
                        nickname: medication.nickname
                    ) ?? medication.displayName
                    rows.append(
                        MedicationStrengthMapping(
                            conceptIdentifier: medication.conceptIdentifier,
                            medicationLabel: label,
                            milligramsPerCount: 0,
                            isConfirmed: false,
                            suggestedLabel: nil
                        )
                    )
                }
            }
        }
        return rows.sorted { $0.medicationLabel.localizedCaseInsensitiveCompare($1.medicationLabel) == .orderedAscending }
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

    private func commitCustomLabelName() {
        settings.setCustomLabelName(customLabelDraft)
        customLabelDraft = settings.customLabelName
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
            await health.importRecent(into: modelContext, days: settings.importHistoryDays, settings: settings)
            statusMessage = health.lastImportMessage
        } catch {
            statusMessage = "Apple Health permission was not completed."
        }
    }

    private func shareManualExport() {
        guard !isExporting else { return }
        isExporting = true
        statusMessage = "Preparing share…"
        Task { @MainActor in
            defer { isExporting = false }
            do {
                // Do not wait on the medications sheet here — that hung Share with no UI.
                await health.refreshBeforeExport(
                    into: modelContext,
                    days: settings.importHistoryDays,
                    promptForMedicationsIfNeeded: false,
                    settings: settings
                )
                let range = exportRange.dates()
                let options = ExportOptions(
                    includeCustomLabel: settings.shouldIncludeCustomLabelInExport,
                    customLabelName: settings.normalizedCustomLabelName,
                    startDate: range.start,
                    endDate: range.end,
                    timeZone: .current,
                    strengthMappings: settings.medicationStrengthMappings
                )
                let package = try ExportService.build(from: modelContext, options: options)
                let files = try ExportService.writeTemporaryFiles(package)
                guard !files.isEmpty else {
                    statusMessage = "Export did not finish. No files were created."
                    return
                }
                shareItems = files
                settings.lastExportAt = Date()
                statusMessage = nil
                // Present after items are assigned so the activity controller is not empty.
                showShare = false
                await Task.yield()
                showShare = true
            } catch {
                statusMessage = "Share failed. \(error.localizedDescription)"
                showShare = false
            }
        }
    }

    private func exportToFolder() {
        guard !isExporting else { return }
        isExporting = true
        statusMessage = "Preparing folder export…"
        Task { @MainActor in
            defer { isExporting = false }
            do {
                if settings.folderBookmark == nil {
                    statusMessage = "Choose a folder first. Mindnight creates a Midnight folder there for exports."
                    showFolderPicker = true
                    return
                }
                await health.refreshBeforeExport(
                    into: modelContext,
                    days: settings.importHistoryDays,
                    promptForMedicationsIfNeeded: false,
                    settings: settings
                )
                try FolderExportService.exportFullLog(context: modelContext, settings: settings)
                statusMessage = "Full log written to the chosen folder."
            } catch {
                statusMessage = error.localizedDescription
                switch error as? FolderExportError {
                case .noFolder, .staleBookmark, .accessDenied:
                    showFolderPicker = true
                default:
                    break
                }
            }
        }
    }
}

private struct MedicationStrengthEditor: View {
    let row: MedicationStrengthMapping
    let onChange: (MedicationStrengthMapping) -> Void

    @State private var label: String
    @State private var milligrams: Double
    @State private var confirmed: Bool

    init(row: MedicationStrengthMapping, onChange: @escaping (MedicationStrengthMapping) -> Void) {
        self.row = row
        self.onChange = onChange
        _label = State(initialValue: row.medicationLabel)
        _milligrams = State(initialValue: row.milligramsPerCount)
        _confirmed = State(initialValue: row.isConfirmed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Medication label", text: $label)
            if let suggested = row.suggestedLabel {
                Text("Suggestion: \(suggested). Confirm before export uses mg.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Text("mg per count")
                Spacer()
                TextField(
                    "mg",
                    value: $milligrams,
                    format: .number.precision(.fractionLength(0...2))
                )
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
            }
            if confirmed {
                Label("Confirmed for export", systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(MindnightTheme.accent)
                Button("Clear confirmation") {
                    confirmed = false
                    persist()
                }
            } else {
                Button("Confirm strength mapping") {
                    confirmed = true
                    persist()
                }
                .disabled(milligrams <= 0 || label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.vertical, 4)
        .onChange(of: label) { _, _ in
            confirmed = false
            persist()
        }
        .onChange(of: milligrams) { _, _ in
            confirmed = false
            persist()
        }
    }

    private func persist() {
        onChange(
            MedicationStrengthMapping(
                conceptIdentifier: row.conceptIdentifier,
                medicationLabel: label.trimmingCharacters(in: .whitespacesAndNewlines),
                milligramsPerCount: milligrams,
                isConfirmed: confirmed,
                suggestedLabel: row.suggestedLabel
            )
        )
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
