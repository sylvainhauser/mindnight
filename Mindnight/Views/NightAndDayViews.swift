import SwiftUI
import SwiftData

struct NightEventView: View {
    var eventID: UUID

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query private var events: [NightEvent]

    @State private var selectedTags: Set<String> = []
    @State private var note = ""
    @State private var recordedReturn = false
    @State private var returnTime = Date()
    @State private var loaded = false

    var body: some View {
        Form {
            if let event {
                Section {
                    Text(TimeFormatting.displayDateTime(event.occurredAt))
                        .font(.title3)
                    Text("The time was saved automatically.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Optional tags") {
                    FlexibleChipWrap(options: TagCatalog.night, selection: $selectedTags)
                }

                Section("Return to sleep") {
                    Toggle("Add estimated return time", isOn: $recordedReturn)
                    if recordedReturn {
                        DatePicker("Return time", selection: $returnTime, displayedComponents: .hourAndMinute)
                    } else {
                        Text("You can estimate this in the morning instead.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    OptionalNoteField(title: "Optional note", text: $note)
                }

                Section {
                    PrimarySaveButton(title: "Save", action: save)
                    Button("Delete awakening", role: .destructive) {
                        modelContext.delete(event)
                        try? modelContext.save()
                        dismiss()
                    }
                }
            } else {
                Text("This awakening is no longer available.")
            }
        }
        .scrollContentBackground(.hidden)
        .mindnightScreen()
        .preferredColorScheme(.dark)
        .navigationTitle("Night awakening")
        .onAppear(perform: load)
    }

    private var event: NightEvent? {
        events.first { $0.id == eventID }
    }

    private func load() {
        guard !loaded, let event else { return }
        loaded = true
        selectedTags = Set(event.tags)
        note = event.note ?? ""
        if let returned = event.returnToSleepAt {
            recordedReturn = true
            returnTime = returned
        }
    }

    private func save() {
        guard let event else { return }
        event.tags = Array(selectedTags).sorted()
        event.note = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
        if recordedReturn {
            event.returnToSleepAt = TimeFormatting.combine(day: event.occurredAt, time: returnTime)
        } else {
            event.returnToSleepAt = nil
        }
        event.touch()
        try? modelContext.save()
        dismiss()
    }
}

struct DaytimeEventView: View {
    var existingID: UUID?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \DaytimeEvent.occurredAt, order: .reverse) private var events: [DaytimeEvent]

    @State private var selectedTags: Set<String> = []
    @State private var intensity: Int?
    @State private var note = ""
    @State private var contextText = ""
    @State private var loaded = false

    var body: some View {
        Form {
            Section("What stood out") {
                FlexibleChipWrap(options: TagCatalog.daytime, selection: $selectedTags)
            }
            Section {
                ScalePicker(title: "Intensity", lowLabel: "Weak", highLabel: "Strong", value: $intensity)
            }
            Section {
                OptionalNoteField(title: "Context", text: $contextText)
                OptionalNoteField(title: "Optional note", text: $note)
            }
            Section {
                PrimarySaveButton(title: "Save daytime event", action: save)
                if existingID != nil {
                    Button("Delete event", role: .destructive, action: deleteExisting)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .mindnightScreen()
        .navigationTitle("Daytime")
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let existingID, let existing = events.first(where: { $0.id == existingID }) else { return }
        selectedTags = Set(existing.tags)
        intensity = existing.intensity
        note = existing.note ?? ""
        contextText = existing.context ?? ""
    }

    private func save() {
        let record: DaytimeEvent
        if let existingID, let existing = events.first(where: { $0.id == existingID }) {
            record = existing
        } else {
            record = DaytimeEvent()
            modelContext.insert(record)
        }
        record.tags = Array(selectedTags).sorted()
        record.intensity = intensity
        record.note = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
        record.context = contextText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : contextText
        record.occurredAt = existingID == nil ? Date() : record.occurredAt
        record.touch()
        try? modelContext.save()
        dismiss()
    }

    private func deleteExisting() {
        guard let existingID, let existing = events.first(where: { $0.id == existingID }) else { return }
        modelContext.delete(existing)
        try? modelContext.save()
        dismiss()
    }
}
