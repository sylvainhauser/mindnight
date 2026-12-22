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
    @State private var sStatus: OptionalYesNo = .notRecorded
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

            if settings.showSField {
                Section("S") {
                    Text("Optional. Not recorded is kept separate from No.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    HStack {
                        ForEach(OptionalYesNo.allCases) { option in
                            ChipToggle(title: option.label, selected: sStatus == option) {
                                sStatus = option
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
        sStatus = existing.sStatus ?? .notRecorded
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
        if settings.showSField {
            record.sStatus = sStatus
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
