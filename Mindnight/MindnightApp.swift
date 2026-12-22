import SwiftUI
import SwiftData
import HealthKit
import HealthKitUI

@main
struct MindnightApp: App {
    private let container = Persistence.makeContainer()
    @StateObject private var settings = AppSettings.shared
    @StateObject private var lock = LockController()
    @StateObject private var health = HealthKitService.shared

    var body: some Scene {
        WindowGroup {
            RootView(container: container)
                .environmentObject(settings)
                .environmentObject(lock)
                .environmentObject(health)
                .tint(MindnightTheme.accent)
        }
        .modelContainer(container)
    }
}

extension Notification.Name {
    static let mindnightRequestMedicationAccess = Notification.Name("mindnightRequestMedicationAccess")
}

struct RootView: View {
    var container: ModelContainer

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var lock: LockController
    @EnvironmentObject private var health: HealthKitService
    @Environment(\.scenePhase) private var scenePhase
    @State private var medicationAuthTrigger = false

    var body: some View {
        ZStack {
            HomeView()
            if settings.lockEnabled && lock.isLocked {
                LockView(lock: lock)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
                    .zIndex(1)
            } else if scenePhase != .active {
                PrivacyCover()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
                    .zIndex(1)
            }
        }
        .healthDataAccessRequest(
            store: health.store,
            objectType: .userAnnotatedMedicationType(),
            trigger: medicationAuthTrigger
        ) { _ in
            Task { @MainActor in
                health.medicationAccessRequestFinished()
                await health.importRecent(
                    into: container.mainContext,
                    days: settings.importHistoryDays,
                    settings: settings
                )
            }
        }
        .onAppear {
            lock.lockIfNeeded(enabled: settings.lockEnabled)
            try? CustomLabel.migrateStoredValues(in: container.mainContext)
            Task { @MainActor in
                await ReminderService.reschedule(using: settings)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, settings.lockEnabled {
                lock.isLocked = true
            }
            if phase == .active, settings.healthAccessRequested {
                Task { @MainActor in
                    await health.importRecent(
                        into: container.mainContext,
                        days: settings.importHistoryDays,
                        settings: settings
                    )
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mindnightRequestMedicationAccess)) { _ in
            medicationAuthTrigger.toggle()
        }
    }
}
