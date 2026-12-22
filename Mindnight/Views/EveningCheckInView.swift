import SwiftUI
import SwiftData

struct EveningCheckInView: View {
    var existingID: UUID?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings
    @Query(sort: \CheckIn.occurredAt, order: .reverse) private var checkIns: [CheckIn]

    @State private var workload: Int?
    @State private var focus: Int?
    @State private var restlessness: Int?
    @State private var fatigue: Int?
    @State private var mood: Int?
    @State private var workStress: WorkStressValue = .notRecorded
    @State private var projectIntensity: PersonalProjectIntensity = .notRecorded
    @State private var adhdBenefit: ADHDMedicationBenefit = .notRecorded
    @State private var alcoholNotRecorded = true
    @State private var alcoholDrinks: Double = 0
    @State private var customLabelStatus: OptionalYesNo = .notRecorded
    @State private var note = ""
    @State private var loaded = false

    var body: some View {
        Form {
            Section {
                ScalePicker(title: "Mental workload", lowLabel: "Very low", highLabel: "Very intense", value: $workload)
                ScalePicker(title: "Focus", lowLabel: "Very difficult", highLabel: "Very effective", value: $focus)
                ScalePicker(title: "Mental restlessness", lowLabel: "Calm", highLabel: "Very active", value: $restlessness)
                ScalePicker(title: "Physical fatigue", lowLabel: "Not tired", highLabel: "Exhausted", value: $fatigue)
                ScalePicker(title: "Mood", lowLabel: "Very low", highLabel: "Very good", value: $mood)
            }

            Section("Work stress") {
                Text("How stressful was work today? This is separate from mental workload.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                workStressRow
            }

            Section("Personal project intensity") {
                Text("Optional. One tap. Separate from work stress.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                FlexibleChipList(
                    options: PersonalProjectIntensity.allCases.filter { $0 != .notRecorded }.map { ($0.label, $0) },
                    selection: $projectIntensity
                )
                ChipToggle(title: PersonalProjectIntensity.notRecorded.label, selected: projectIntensity == .notRecorded) {
                    projectIntensity = .notRecorded
                }
            }

            Section("Perceived ADHD medication benefit") {
                Text("Optional. 1–5, or Not taken / Unable to assess.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack {
                    ForEach([ADHDMedicationBenefit.one, .two, .three, .four, .five]) { value in
                        ChipToggle(title: value.label, selected: adhdBenefit == value) {
                            adhdBenefit = value
                        }
                    }
                }
                HStack {
                    ChipToggle(title: ADHDMedicationBenefit.notTaken.label, selected: adhdBenefit == .notTaken) {
                        adhdBenefit = .notTaken
                    }
                    ChipToggle(title: ADHDMedicationBenefit.unableToAssess.label, selected: adhdBenefit == .unableToAssess) {
                        adhdBenefit = .unableToAssess
                    }
                    ChipToggle(title: ADHDMedicationBenefit.notRecorded.label, selected: adhdBenefit == .notRecorded) {
                        adhdBenefit = .notRecorded
                    }
                }
            }

            Section("Alcohol") {
                Text("Optional. Australian standard drinks, or Not recorded.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                ChipToggle(title: "Not recorded", selected: alcoholNotRecorded) {
                    alcoholNotRecorded = true
                }
                if !alcoholNotRecorded {
                    Stepper(
                        value: $alcoholDrinks,
                        in: 0...20,
                        step: 0.5
                    ) {
                        Text(alcoholDrinks == 1 ? "1 standard drink" : "\(formatDrinks(alcoholDrinks)) standard drinks")
                    }
                } else {
                    Button("Record standard drinks") {
                        alcoholNotRecorded = false
                        alcoholDrinks = 0
                    }
                }
            }

            if settings.isCustomLabelVisible {
                Section(settings.normalizedCustomLabelName) {
                    Text("Optional. Not recorded is kept separate from No.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    HStack {
                        ForEach(OptionalYesNo.allCases) { option in
                            ChipToggle(title: option.label, selected: customLabelStatus == option) {
                                customLabelStatus = option
                            }
                        }
                    }
                }
            }

            Section {
                OptionalNoteField(title: "Optional note", text: $note)
            }

            Section {
                PrimarySaveButton(title: "Save evening check-in", action: save)
                if existingID != nil {
                    Button("Delete evening check-in", role: .destructive, action: deleteExisting)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .mindnightScreen()
        .navigationTitle("Evening")
        .onAppear(perform: load)
    }

    private var workStressRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ForEach([WorkStressValue.one, .two, .three, .four, .five]) { value in
                    ChipToggle(title: value.label, selected: workStress == value) {
                        workStress = value
                    }
                }
            }
            HStack {
                ChipToggle(title: WorkStressValue.notWorkday.label, selected: workStress == .notWorkday) {
                    workStress = .notWorkday
                }
                ChipToggle(title: WorkStressValue.notRecorded.label, selected: workStress == .notRecorded) {
                    workStress = .notRecorded
                }
            }
        }
    }

    private func formatDrinks(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let existingID, let existing = checkIns.first(where: { $0.id == existingID }) else { return }
        workload = existing.mentalWorkload
        focus = existing.focus
        restlessness = existing.mentalRestlessness
        fatigue = existing.physicalFatigue
        mood = existing.mood
        workStress = existing.workStress ?? .notRecorded
        projectIntensity = existing.personalProjectIntensity ?? .notRecorded
        adhdBenefit = existing.adhdMedicationBenefit ?? .notRecorded
        if existing.alcoholStatus == .recorded {
            alcoholNotRecorded = false
            alcoholDrinks = existing.alcoholStandardDrinks ?? 0
        } else {
            alcoholNotRecorded = true
        }
        customLabelStatus = existing.customLabelStatus ?? .notRecorded
        note = existing.eveningNote ?? ""
    }

    private func save() {
        let record: CheckIn
        if let existingID, let existing = checkIns.first(where: { $0.id == existingID }) {
            record = existing
        } else {
            record = CheckIn(kind: .evening)
            modelContext.insert(record)
        }
        record.occurredAt = Date()
        record.mentalWorkload = workload
        record.focus = focus
        record.mentalRestlessness = restlessness
        record.physicalFatigue = fatigue
        record.mood = mood
        record.workStress = workStress
        record.personalProjectIntensity = projectIntensity
        record.adhdMedicationBenefit = adhdBenefit
        if alcoholNotRecorded {
            record.alcoholStatus = .notRecorded
            record.alcoholStandardDrinks = nil
        } else {
            record.alcoholStatus = .recorded
            record.alcoholStandardDrinks = alcoholDrinks
        }
        if settings.isCustomLabelVisible {
            record.customLabelStatus = customLabelStatus
        }
        record.eveningNote = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
        record.suggestedBedtime = Date()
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

private struct FlexibleChipList<Value: Hashable>: View {
    let options: [(String, Value)]
    @Binding var selection: Value

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                ChipToggle(title: option.0, selected: selection == option.1) {
                    selection = option.1
                }
            }
        }
    }
}
