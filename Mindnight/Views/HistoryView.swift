import SwiftUI
import SwiftData

struct HistoryView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var settings: AppSettings
    @Query(sort: \CheckIn.occurredAt, order: .reverse) private var checkIns: [CheckIn]
    @Query(sort: \NightEvent.occurredAt, order: .reverse) private var nightEvents: [NightEvent]
    @Query(sort: \DaytimeEvent.occurredAt, order: .reverse) private var daytimeEvents: [DaytimeEvent]
    @Query(sort: \MedicationDose.occurredAt, order: .reverse) private var doses: [MedicationDose]
    @Query(sort: \WorkoutRecord.startedAt, order: .reverse) private var workouts: [WorkoutRecord]
    @Query(sort: \DailySteps.localDate, order: .reverse) private var steps: [DailySteps]

    var body: some View {
        List {
            Section("Check-ins") {
                if checkIns.isEmpty {
                    Text("No check-ins yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(checkIns, id: \.id) { checkIn in
                    NavigationLink {
                        if checkIn.kind == .morning {
                            MorningCheckInView(existingID: checkIn.id)
                        } else {
                            EveningCheckInView(existingID: checkIn.id)
                        }
                    } label: {
                        historyRow(
                            title: checkIn.kind == .morning ? "Morning check-in" : "Evening check-in",
                            subtitle: historySubtitle(for: checkIn)
                        )
                    }
                }
            }

            Section("Night awakenings") {
                if nightEvents.isEmpty {
                    Text("No night awakenings yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(nightEvents, id: \.id) { event in
                    NavigationLink {
                        NightEventView(eventID: event.id)
                    } label: {
                        historyRow(title: "Night awakening", subtitle: TimeFormatting.displayDateTime(event.occurredAt))
                    }
                }
                .onDelete { indexSet in
                    for index in indexSet {
                        modelContext.delete(nightEvents[index])
                    }
                    try? modelContext.save()
                }
            }

            Section("Daytime events") {
                if daytimeEvents.isEmpty {
                    Text("No daytime events yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(daytimeEvents, id: \.id) { event in
                    NavigationLink {
                        DaytimeEventView(existingID: event.id)
                    } label: {
                        historyRow(
                            title: event.tags.isEmpty ? "Daytime event" : event.tags.joined(separator: ", "),
                            subtitle: TimeFormatting.displayDateTime(event.occurredAt)
                        )
                    }
                }
            }

            Section("Medications from Apple Health") {
                if doses.isEmpty {
                    Text("No authorised medication doses imported.")
                        .foregroundStyle(.secondary)
                }
                ForEach(doses, id: \.healthKitUUID) { dose in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(
                            MedicationNaming.preferredLabel(
                                displayName: dose.medicationDisplayName,
                                nickname: dose.medicationNickname
                            ) ?? dose.medicationName
                        )
                        Text("\(dose.statusRaw) · \(dose.doseQuantity.map { String($0) } ?? "quantity not recorded") \(dose.unit)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Logged \(TimeFormatting.displayDateTime(dose.occurredAt))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let scheduled = dose.scheduledAt {
                            Text("Scheduled \(TimeFormatting.displayDateTime(scheduled))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section("Workouts from Apple Health") {
                if workouts.isEmpty {
                    Text("No workouts imported.")
                        .foregroundStyle(.secondary)
                }
                ForEach(workouts, id: \.healthKitUUID) { workout in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(workout.activityName)
                        Text("\(Int(workout.durationSeconds / 60)) min · \(TimeFormatting.displayDateTime(workout.startedAt))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Daily steps from Apple Health") {
                if steps.isEmpty {
                    Text("No daily step totals imported.")
                        .foregroundStyle(.secondary)
                }
                ForEach(steps, id: \.localDate) { day in
                    HStack {
                        Text(day.localDate)
                        Spacer()
                        Text(stepLabel(day))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("History")
    }

    private func historyRow(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func historySubtitle(for checkIn: CheckIn) -> String {
        var parts = [TimeFormatting.displayDateTime(checkIn.occurredAt)]
        if checkIn.kind == .evening, settings.isCustomLabelVisible, let status = checkIn.customLabelStatus {
            parts.append("\(settings.normalizedCustomLabelName): \(status.label)")
        }
        return parts.joined(separator: " · ")
    }

    private func stepLabel(_ day: DailySteps) -> String {
        switch day.availability {
        case .missing:
            return "Missing"
        case .zero:
            return "0"
        case .partial:
            if let count = day.stepCount {
                return "\(Int(count)) so far"
            }
            return "Partial"
        case .present:
            return day.stepCount.map { "\(Int($0))" } ?? "Missing"
        case .unavailable:
            return "Unavailable"
        case .denied:
            return "Denied"
        }
    }
}
