import SwiftUI
import SwiftData

struct MorningCheckInView: View {
    var existingID: UUID?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CheckIn.occurredAt, order: .reverse) private var checkIns: [CheckIn]
    @Query(sort: \NightEvent.occurredAt, order: .reverse) private var nightEvents: [NightEvent]

    @State private var bedtime = Date()
    @State private var wakeTime = Date()
    @State private var hasBedtime = false
    @State private var hasWakeTime = false
    @State private var didSeedBedtime = false
    @State private var awakeningChoice: Int? = nil
    @State private var exactAwakenings = 4
    @State private var useExactAwakenings = false
    @State private var minutesChoice: Int? = nil
    @State private var customMinutes = 45
    @State private var useCustomMinutes = false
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
                chipRow(options: [("0", 0), ("1", 1), ("2", 2), ("3+", 3)], selection: $awakeningChoice) {
                    useExactAwakenings = false
                }
                Toggle("Enter exact number", isOn: $useExactAwakenings)
                if useExactAwakenings {
                    Stepper("Awakenings: \(exactAwakenings)", value: $exactAwakenings, in: 0...20)
                }
                if nightAwakeningCount > 0 {
                    Text("Night log recorded \(nightAwakeningCount) awakening\(nightAwakeningCount == 1 ? "" : "s"). Confirm or correct.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Minutes awake overnight") {
                chipRow(options: [("0", 0), ("15", 15), ("30", 30), ("60", 60), ("90", 90), ("120+", 120)], selection: $minutesChoice) {
                    useCustomMinutes = false
                }
                Toggle("Custom minutes", isOn: $useCustomMinutes)
                if useCustomMinutes {
                    Stepper("Minutes: \(customMinutes)", value: $customMinutes, in: 0...600, step: 5)
                }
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
                Button("Save morning check-in") { save() }
                    .frame(maxWidth: .infinity, minHeight: 44)
                if existingID != nil {
                    Button("Delete morning check-in", role: .destructive, action: deleteExisting)
                }
            }
        }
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

    private func chipRow(options: [(String, Int)], selection: Binding<Int?>, onPick: @escaping () -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                ForEach(options, id: \.1) { option in
                    ChipToggle(title: option.0, selected: selection.wrappedValue == option.1 && !useExactIfNeeded(selection)) {
                        selection.wrappedValue = option.1
                        onPick()
                    }
                }
                ChipToggle(title: "Skip", selected: selection.wrappedValue == nil) {
                    selection.wrappedValue = nil
                    onPick()
                }
            }
        }
    }

    private func useExactIfNeeded(_ selection: Binding<Int?>) -> Bool {
        if selection.wrappedValue == awakeningChoice { return useExactAwakenings }
        if selection.wrappedValue == minutesChoice { return useCustomMinutes }
        return false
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
            if existing.awakeningCountIsExact, let count = existing.awakeningCount {
                useExactAwakenings = true
                exactAwakenings = count
            } else {
                awakeningChoice = existing.awakeningCount
            }
            if existing.minutesAwakeIsCustom, let minutes = existing.minutesAwake {
                useCustomMinutes = true
                customMinutes = minutes
            } else {
                minutesChoice = existing.minutesAwake
            }
            sleepQuality = existing.sleepQuality
            morningEnergy = existing.morningEnergy
            note = existing.morningNote ?? ""
            selectedThoughts = Set((existing.morningNote ?? "").isEmpty ? [] : [])
            return
        }

        // New morning check-in: keep bedtime and wake-up unknown unless evening suggested a bedtime.
        hasBedtime = false
        hasWakeTime = false
        didSeedBedtime = false
        if let evening = checkIns.first(where: { $0.kind == .evening }),
           let suggested = evening.suggestedBedtime {
            bedtime = suggested
            hasBedtime = true
            didSeedBedtime = true
        }
        if nightAwakeningCount > 0 {
            awakeningChoice = min(nightAwakeningCount, 3)
        }
    }

    /// Used only when the person turns Bedtime known on without an evening prefill.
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
        if useExactAwakenings {
            record.awakeningCount = exactAwakenings
            record.awakeningCountIsExact = true
        } else {
            record.awakeningCount = awakeningChoice
            record.awakeningCountIsExact = false
        }
        if useCustomMinutes {
            record.minutesAwake = customMinutes
            record.minutesAwakeIsCustom = true
        } else {
            record.minutesAwake = minutesChoice
            record.minutesAwakeIsCustom = false
        }
        record.sleepQuality = sleepQuality
        record.morningEnergy = morningEnergy
        let thoughtText = selectedThoughts.sorted().joined(separator: ", ")
        let combined = [thoughtText, note.trimmingCharacters(in: .whitespacesAndNewlines)]
            .filter { !$0.isEmpty }
            .joined(separator: " — ")
        record.morningNote = combined.isEmpty ? nil : combined
        record.touch()
        try? modelContext.save()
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
