import Foundation
import UserNotifications

/// Powiadomienia o zmianach w planie i przypomnienia przed lekcją.
@MainActor
final class Notifier {
    private let center = UNUserNotificationCenter.current()
    private static let reminderPrefix = "macclass.reminder."

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func announce(changes: [Lesson]) {
        for lesson in changes.prefix(5) {
            let (title, body) = ChangeDetector.describe(lesson)
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            center.add(UNNotificationRequest(identifier: "macclass.change.\(lesson.id)", content: content, trigger: nil))
        }
    }

    /// Przypomnienia `minutesBefore` min przed każdą nieodwołaną lekcją z najbliższych 24 h.
    func scheduleReminders(for lessons: [Lesson], minutesBefore: Int, now: Date = Date()) async {
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(Self.reminderPrefix) })
        guard minutesBefore > 0 else { return }

        let horizon = now.addingTimeInterval(86_400)
        for lesson in lessons where !lesson.isCanceled {
            let fireDate = lesson.start.addingTimeInterval(-Double(minutesBefore) * 60)
            guard fireDate > now, fireDate < horizon else { continue }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Za \(minutesBefore) min: \(lesson.subject)")
            content.body = [lesson.classroom.map { String(localized: "sala \($0)") }, lesson.teacher].compactMap { $0 }.joined(separator: " · ")
            let components = SchoolCalendar.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: Self.reminderPrefix + lesson.id, content: content, trigger: trigger))
        }
    }

    func removeAll() {
        center.removeAllPendingNotificationRequests()
    }
}
