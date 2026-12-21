import Foundation
import UserNotifications

enum ReminderService {
    static let morningID = "mindnight.morning"
    static let eveningID = "mindnight.evening"

    static func requestPermission() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        } catch {
            return false
        }
    }

    @MainActor
    static func reschedule(using settings: AppSettings) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [morningID, eveningID])

        if settings.morningReminderEnabled {
            await schedule(
                id: morningID,
                hour: settings.morningReminderHour,
                minute: settings.morningReminderMinute,
                title: "Morning check-in",
                body: "A short morning check-in is ready when you are."
            )
        }

        if settings.eveningReminderEnabled {
            await schedule(
                id: eveningID,
                hour: settings.eveningReminderHour,
                minute: settings.eveningReminderMinute,
                title: "Evening check-in",
                body: "A short evening check-in is ready when you are."
            )
        }
    }

    @MainActor
    private static func schedule(id: String, hour: Int, minute: Int, title: String, body: String) async {
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
