import Foundation
import UserNotifications

/// Powiadomienia o zmianach w planie i przypomnienia przed lekcją.
@MainActor
final class Notifier {
    private let center = UNUserNotificationCenter.current()
    private static let reminderPrefix = "period.reminder."
    nonisolated private static let eveningPrefix = "period.evening."
    nonisolated private static let notePrefix = "period.note."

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
            center.add(UNNotificationRequest(identifier: "period.change.\(lesson.id)", content: content, trigger: nil))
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

    /// Nowe wpisy w terminarzu, ogłoszenia i wiadomości (maks. kilka naraz).
    func announce(events: [SchoolEvent], notices: [SchoolNotice], messages: [LibrusMessage]) {
        for event in events.prefix(3) {
            let date = event.date.map { $0.formatted(.dateTime.weekday(.wide).day().month(.wide)) } ?? event.dayKey
            post(id: "period.event.\(event.id)", title: String(localized: "Nowy wpis: \(event.title)"),
                 body: [date, event.content].filter { !$0.isEmpty }.joined(separator: " · "))
        }
        for notice in notices.prefix(2) {
            post(id: "period.notice.\(notice.id)", title: String(localized: "Ogłoszenie: \(notice.subject)"), body: String(notice.content.prefix(180)))
        }
        if messages.count > 3 {
            post(id: "period.messages.\(messages[0].id)", title: String(localized: "Nowe wiadomości w Librusie: \(messages.count)"),
                 body: messages.prefix(3).map { "\($0.sender): \($0.topic)" }.joined(separator: "\n"))
        } else {
            for message in messages {
                post(id: "period.message.\(message.id)", title: String(localized: "Wiadomość od: \(message.sender)"),
                     body: [message.topic, message.preview].filter { !$0.isEmpty }.joined(separator: " — "))
            }
        }
    }

    private func post(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// Wieczorem (o `hour`) dzień przed sprawdzianem lub kartkówką: „Jutro: sprawdzian z fizyki”.
    func scheduleEveningReminders(for events: [SchoolEvent], hour: Int?, now: Date = Date()) async {
        await removePending(prefix: Self.eveningPrefix)
        guard let hour else { return }
        for request in Self.eveningRequests(events: events, hour: hour, now: now) {
            try? await center.add(request)
        }
    }

    /// Jedno powiadomienie na wieczór — zbiera wszystkie sprawdziany z następnego dnia.
    nonisolated static func eveningRequests(events: [SchoolEvent], hour: Int, now: Date) -> [UNNotificationRequest] {
        let calendar = SchoolCalendar.calendar
        let grouped = Dictionary(grouping: events.filter(\.kind.isAssessment), by: \.dayKey)
        return grouped.keys.sorted().compactMap { dayKey -> UNNotificationRequest? in
            guard let day = SchoolCalendar.date(fromDayKey: dayKey),
                  let eve = calendar.date(byAdding: .day, value: -1, to: day),
                  let fire = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: eve),
                  fire > now, fire < now.addingTimeInterval(14 * 86_400) else { return nil }
            let items = grouped[dayKey] ?? []
            let content = UNMutableNotificationContent()
            content.title = items.count == 1
                ? String(localized: "Jutro: \(items[0].title)")
                : String(localized: "Jutro: sprawdziany i kartkówki (\(items.count))")
            content.body = items.map { [$0.title, $0.content].filter { !$0.isEmpty }.joined(separator: " — ") }.joined(separator: "\n")
            content.sound = .default
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            return UNNotificationRequest(identifier: eveningPrefix + dayKey, content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
        }
    }

    /// Notatki do lekcji: powiadomienie 10 min przed lekcją, której dotyczą (najbliższe 24 h).
    func scheduleNoteReminders(lessons: [Lesson], notes: [LessonNote], now: Date = Date()) async {
        await removePending(prefix: Self.notePrefix)
        for (lesson, texts) in Self.noteReminders(lessons: lessons, notes: notes, now: now) {
            let fire = lesson.start.addingTimeInterval(-600)
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Przed lekcją: \(lesson.subject)")
            content.body = texts.joined(separator: "\n")
            content.sound = .default
            let components = SchoolCalendar.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            try? await center.add(UNNotificationRequest(identifier: Self.notePrefix + lesson.id, content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)))
        }
    }

    nonisolated static func noteReminders(lessons: [Lesson], notes: [LessonNote], now: Date) -> [(Lesson, [String])] {
        let horizon = now.addingTimeInterval(86_400)
        return lessons.compactMap { lesson in
            let fire = lesson.start.addingTimeInterval(-600)
            guard !lesson.isCanceled, fire > now, fire < horizon else { return nil }
            let texts = notes.filter { $0.applies(to: lesson) }.map(\.text)
            return texts.isEmpty ? nil : (lesson, texts)
        }
    }

    private func removePending(prefix: String) async {
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
    }

    func removeAll() {
        center.removeAllPendingNotificationRequests()
    }
}
