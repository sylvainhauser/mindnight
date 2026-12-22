import SwiftUI
import SwiftData

struct MorningCheckInView: View {
    var existingID: UUID?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings
    @Query(sort: \CheckIn.occurredAt, order: .reverse) private var checkIns: [CheckIn]
    @Query(sort: \NightEvent.occurredAt, order: .reverse) private var nightEvents: [NightEvent]

    @State private var bedtime = Date()
    @State private var wakeTime = Date()
    @State private var hasBedtime = false
    @State private var hasWakeTime = false
    @State private var didSeedBedtime = false
    @State private var awakeningChoice: Int? = nil
    @State private var minutesAwake = 0
    @State private var sleepQuality: Int?
    @State private var morningEnergy: Int?
    @State private var selectedThoughts: Set<String> = []
    @State private var note = ""
    @State private var loaded = false

    var body: some View {
        Form {
            Section("Sleep times") {
                Toggle("Bedtime known", isOn: bedtimeKnownBinding)
                if hasBedtime {
                    DatePicker("Bedtime", selection: $bedtime)
                }
                Toggle("Wake-up known", isOn: wakeKnownBinding)
                if hasWakeTime {
                    DatePicker("Final wake-up", selection: $wakeTime)
                }
            }

            Section("Awakenings") {
                chipRow(options: [("0", 0), ("1", 1), ("2", 2), ("3+", 3)], selection: $awakeningChoice)
                if nightAwakeningCount > 0 {
                    Text("Night log recorded \(nightAwakeningCount) awakening\(nightAwakeningCount == 1 ? "" : "s"). Confirm or correct.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Minutes awake overnight") {
                HStack {
                    Button {
                        minutesAwake = max(0, minutesAwake - 15)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(MindnightTheme.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Decrease by 15 minutes")

                    Spacer()
                    Text("\(minutesAwake) min")
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                    Spacer()

                    Button {
                        minutesAwake = min(600, minutesAwake + 15)
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(MindnightTheme.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Increase by 15 minutes")
                }
                .padding(.vertical, 4)
            }

            Section {
                ScalePicker(title: "Sleep quality", lowLabel: "Very poor", highLabel: "Very good", value: $sleepQuality)
                ScalePicker(title: "Morning energy", lowLabel: "Exhausted", highLabel: "Energised", value: $morningEnergy)
            }

            Section("Optional thoughts") {
                FlowChips(options: TagCatalog.morningThoughts, selection: $selectedThoughts)
                OptionalNoteField(title: "Short note", text: $note)
            }

            Section {
                PrimarySaveButton(title: "Save morning check-in", action: save)
                if existingID != nil {
                    Button("Delete morning check-in", role: .destructive, action: deleteExisting)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .mindnightScreen()
        .navigationTitle("Morning")
        .onAppear(perform: load)
    }

    private var bedtimeKnownBinding: Binding<Bool> {
        Binding(
            get: { hasBedtime },
            set: { newValue in
                if newValue && !hasBedtime && !didSeedBedtime {
                    bedtime = defaultBedtimeSuggestion()
                    didSeedBedtime = true
                }
                hasBedtime = newValue
            }
        )
    }

    private var wakeKnownBinding: Binding<Bool> {
        Binding(
            get: { hasWakeTime },
            set: { newValue in
                if newValue && !hasWakeTime {
                    wakeTime = Date()
                }
                hasWakeTime = newValue
            }
        )
    }

    private var nightAwakeningCount: Int {
        let today = TimeFormatting.localDateString(for: Date())
        return nightEvents.filter { $0.localDate == today }.count
    }

    private func chipRow(options: [(String, Int)], selection: Binding<Int?>) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(options, id: \.1) { option in
                    ChipToggle(title: option.0, selected: selection.wrappedValue == option.1) {
                        selection.wrappedValue = option.1
                    }
                }
                ChipToggle(title: "Skip", selected: selection.wrappedValue == nil) {
                    selection.wrappedValue = nil
                }
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true

        if let existingID, let existing = checkIns.first(where: { $0.id == existingID }) {
            if let bedtimeValue = existing.bedtime {
                bedtime = bedtimeValue
                hasBedtime = true
                didSeedBedtime = true
            }
            if let wake = existing.wakeTime {
                wakeTime = wake
                hasWakeTime = true
            }
            awakeningChoice = existing.awakeningCount.map { min($0, 3) }
            minutesAwake = existing.minutesAwake ?? 0
            sleepQuality = existing.sleepQuality
            morningEnergy = existing.morningEnergy
            note = existing.morningNote ?? ""
            selectedThoughts = Set((existing.morningNote ?? "").isEmpty ? [] : [])
            return
        }

        hasBedtime = false
        hasWakeTime = false
        didSeedBedtime = false
        minutesAwake = 0

        if let pendingBedtime = settings.pendingBedtime {
            bedtime = pendingBedtime
            hasBedtime = true
            didSeedBedtime = true
        } else if let evening = checkIns.first(where: { $0.kind == .evening }),
                  let suggested = evening.suggestedBedtime {
            bedtime = suggested
            hasBedtime = true
            didSeedBedtime = true
        }

        if let pendingWake = settings.pendingWakeTime {
            wakeTime = pendingWake
            hasWakeTime = true
        }

        if nightAwakeningCount > 0 {
            awakeningChoice = min(nightAwakeningCount, 3)
        }
    }

    private func defaultBedtimeSuggestion() -> Date {
        let calendar = TimeFormatting.calendar()
        let startOfToday = calendar.startOfDay(for: Date())
        let yesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday
        return calendar.date(bySettingHour: 22, minute: 0, second: 0, of: yesterday) ?? yesterday
    }

    private func save() {
        let record: CheckIn
        if let existingID, let existing = checkIns.first(where: { $0.id == existingID }) {
            record = existing
        } else {
            record = CheckIn(kind: .morning)
            modelContext.insert(record)
        }

        record.occurredAt = Date()
        record.bedtime = hasBedtime ? bedtime : nil
        record.wakeTime = hasWakeTime ? wakeTime : nil
        record.awakeningCount = awakeningChoice
        record.awakeningCountIsExact = false
        record.minutesAwake = minutesAwake
        record.minutesAwakeIsCustom = true
        record.sleepQuality = sleepQuality
        record.morningEnergy = morningEnergy
        let thoughtText = selectedThoughts.sorted().joined(separator: ", ")
        let combined = [thoughtText, note.trimmingCharacters(in: .whitespacesAndNewlines)]
            .filter { !$0.isEmpty }
            .joined(separator: " — ")
        record.morningNote = combined.isEmpty ? nil : combined
        record.touch()
        try? modelContext.save()
        settings.clearPendingSleepTimes()
        dismiss()
    }

    private func deleteExisting() {
        guard let existingID, let existing = checkIns.first(where: { $0.id == existingID }) else { return }
        modelContext.delete(existing)
        try? modelContext.save()
        dismiss()
    }
}

struct FlowChips: View {
    let options: [String]
    @Binding var selection: Set<String>

    var body: some View {
        FlexibleChipWrap(options: options, selection: $selection)
    }
}

struct FlexibleChipWrap: View {
    let options: [String]
    @Binding var selection: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows, id: \.self) { row in
                HStack {
                    ForEach(row, id: \.self) { option in
                        ChipToggle(title: option, selected: selection.contains(option)) {
                            if selection.contains(option) {
                                selection.remove(option)
                            } else {
                                selection.insert(option)
                            }
                        }
                    }
                }
            }
        }
    }

    private var rows: [[String]] {
        var result: [[String]] = []
        var current: [String] = []
        for option in options {
            current.append(option)
            if current.count == 2 {
                result.append(current)
                current = []
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
