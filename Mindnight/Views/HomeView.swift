import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var health: HealthKitService
    @Query(sort: \CheckIn.occurredAt, order: .reverse) private var checkIns: [CheckIn]
    @Query(sort: \NightEvent.occurredAt, order: .reverse) private var nightEvents: [NightEvent]
    @Query(sort: \DaytimeEvent.occurredAt, order: .reverse) private var daytimeEvents: [DaytimeEvent]

    @State private var path = NavigationPath()
    @State private var quickStatus: String?

    private var today: String {
        TimeFormatting.localDateString(for: Date())
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Today")
                            .font(.largeTitle.weight(.semibold))
                        Text(TimeFormatting.displayDate(Date()))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)

                    HStack(alignment: .top, spacing: 12) {
                        HalfWidthActionButton(
                            title: "Sleep",
                            subtitle: settings.pendingBedtime.map { "Bedtime \(TimeFormatting.displayTime($0))" } ?? "Tap to record now",
                            systemImage: "bed.double.fill",
                            pressed: settings.pendingBedtime != nil
                        ) {
                            let saved = settings.toggleSleepNow()
                            quickStatus = saved
                                ? "Bedtime saved for the next morning check-in."
                                : "Bedtime cleared."
                        }
                        .frame(maxWidth: .infinity)

                        HalfWidthActionButton(
                            title: "Wake up",
                            subtitle: settings.pendingWakeTime.map { "Wake \(TimeFormatting.displayTime($0))" } ?? "Tap to record now",
                            systemImage: "sun.horizon.fill",
                            pressed: settings.pendingWakeTime != nil
                        ) {
                            let saved = settings.toggleWakeNow()
                            quickStatus = saved
                                ? "Wake time saved for the next morning check-in."
                                : "Wake time cleared."
                        }
                        .frame(maxWidth: .infinity)
                    }

                    if let quickStatus {
                        Text(quickStatus)
                            .font(.footnote)
                            .foregroundStyle(MindnightTheme.accent)
                    }

                    LargeActionButton(
                        title: "Morning check-in",
                        subtitle: morningDone ? "Saved. Tap to edit." : "Sleep and morning energy",
                        systemImage: "sunrise",
                        completed: morningDone
                    ) {
                        path.append(Route.morning(existingMorning?.id))
                    }

                    LargeActionButton(
                        title: "Daytime event",
                        subtitle: "Focus, energy, or mood during the day",
                        systemImage: "sun.max"
                    ) {
                        path.append(Route.daytime(nil))
                    }

                    LargeActionButton(
                        title: "Evening check-in",
                        subtitle: eveningDone ? "Saved. Tap to edit." : "Workload, focus, and mood",
                        systemImage: "sunset",
                        completed: eveningDone
                    ) {
                        path.append(Route.evening(existingEvening?.id))
                    }

                    LargeActionButton(
                        title: "Night awakening",
                        subtitle: "One tap records the time",
                        systemImage: "moon"
                    ) {
                        recordNightAwakening()
                    }

                    recentSection

                    if let lastExport = settings.lastExportAt {
                        Text("Last export: \(TimeFormatting.displayDateTime(lastExport))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("No export yet.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .mindnightScreen()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink("History") { HistoryView() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink("Settings") { SettingsView() }
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .morning(let id):
                    MorningCheckInView(existingID: id)
                case .evening(let id):
                    EveningCheckInView(existingID: id)
                case .daytime(let id):
                    DaytimeEventView(existingID: id)
                case .night(let id):
                    NightEventView(eventID: id)
                }
            }
        }
        .task { @MainActor in
            guard settings.healthAccessRequested else { return }
            // importRecent never throws; HealthKit failures are recorded as denied/unavailable.
            await health.importRecent(
                into: modelContext,
                days: settings.importHistoryDays,
                settings: settings
            )
        }
    }

    private var existingMorning: CheckIn? {
        checkIns.first { $0.kind == .morning && $0.localDate == today }
    }

    private var existingEvening: CheckIn? {
        checkIns.first { $0.kind == .evening && $0.localDate == today }
    }

    private var morningDone: Bool { existingMorning != nil }
    private var eveningDone: Bool { existingEvening != nil }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent")
                .font(.headline)
            if recentItems.isEmpty {
                Text("Nothing recorded yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(recentItems, id: \.id) { item in
                    Button {
                        path.append(item.route)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(item.title)
                                Text(item.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 8)
    }

    private var recentItems: [RecentItem] {
        var items: [RecentItem] = []
        items += checkIns.prefix(6).map {
            RecentItem(
                id: $0.id.uuidString,
                title: $0.kind == .morning ? "Morning check-in" : "Evening check-in",
                subtitle: TimeFormatting.displayDateTime($0.occurredAt),
                route: $0.kind == .morning ? .morning($0.id) : .evening($0.id)
            )
        }
        items += nightEvents.prefix(4).map {
            RecentItem(
                id: $0.id.uuidString,
                title: "Night awakening",
                subtitle: TimeFormatting.displayDateTime($0.occurredAt),
                route: .night($0.id)
            )
        }
        items += daytimeEvents.prefix(4).map {
            RecentItem(
                id: $0.id.uuidString,
                title: "Daytime event",
                subtitle: TimeFormatting.displayDateTime($0.occurredAt),
                route: .daytime($0.id)
            )
        }
        return Array(items.sorted { $0.subtitle > $1.subtitle }.prefix(8))
    }

    private func recordNightAwakening() {
        let event = NightEvent()
        modelContext.insert(event)
        try? modelContext.save()
        path.append(Route.night(event.id))
    }
}

private struct RecentItem {
    var id: String
    var title: String
    var subtitle: String
    var route: Route
}

enum Route: Hashable {
    case morning(UUID?)
    case evening(UUID?)
    case daytime(UUID?)
    case night(UUID)
}

#Preview {
    HomeView()
        .environmentObject(AppSettings())
        .environmentObject(HealthKitService.shared)
        .modelContainer(Persistence.previewContainer())
}
