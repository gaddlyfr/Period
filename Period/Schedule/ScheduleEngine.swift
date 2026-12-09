import Foundation

/// Co dzieje się teraz — na podstawie planu i bieżącej godziny. Odwołane lekcje są pomijane.
enum NowStatus: Equatable {
    case lesson(Lesson, endsAt: Date)
    case breakTime(next: Lesson)
    case beforeSchool(next: Lesson)
    case dayOver(next: Lesson?)
    case noLessons
}

enum ScheduleEngine {
    static func status(at now: Date, lessons: [Lesson]) -> NowStatus {
        let active = lessons.filter { !$0.isCanceled }.sorted { $0.start < $1.start }
        guard !active.isEmpty else { return .noLessons }

        if let current = active.first(where: { $0.start <= now && now < $0.end }) {
            return .lesson(current, endsAt: current.end)
        }
        let todayKey = SchoolCalendar.dayKey(now)
        let next = active.first { $0.start > now }
        if let next, next.dayKey == todayKey {
            let hadLessonToday = active.contains { $0.dayKey == todayKey && $0.end <= now }
            return hadLessonToday ? .breakTime(next: next) : .beforeSchool(next: next)
        }
        return .dayOver(next: next)
    }

    /// Lekcje danego dnia (z odwołanymi — w widoku są przekreślone).
    static func lessons(on dayKey: String, from lessons: [Lesson]) -> [Lesson] {
        lessons.filter { $0.dayKey == dayKey }.sorted { ($0.lessonNo, $0.start) < ($1.lessonNo, $1.start) }
    }

    /// Krótki tekst do paska menu, np. „Matematyka · 12 min”.
    static func menuTitle(for status: NowStatus, now: Date, maxSubjectLength: Int = 16) -> String {
        func short(_ subject: String) -> String {
            subject.count > maxSubjectLength ? String(subject.prefix(maxSubjectLength - 1)) + "…" : subject
        }
        switch status {
        case let .lesson(lesson, endsAt):
            return "\(short(lesson.subject)) · \(minutesText(until: endsAt, from: now))"
        case let .breakTime(next):
            return String(localized: "Przerwa → \(short(next.subject)) za \(minutesText(until: next.start, from: now))")
        case let .beforeSchool(next):
            if next.start.timeIntervalSince(now) <= 3600 {
                return "\(short(next.subject)) za \(minutesText(until: next.start, from: now))"
            }
            return "\(short(next.subject)) \(timeText(next.start))"
        case .dayOver, .noLessons:
            return ""
        }
    }

    static func minutesText(until date: Date, from now: Date) -> String {
        let minutes = max(0, Int((date.timeIntervalSince(now) / 60).rounded(.up)))
        if minutes >= 60 {
            return String(format: "%d h %02d min", minutes / 60, minutes % 60)
        }
        return "\(minutes) min"
    }

    static func timeText(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    /// Postęp bieżącej lekcji 0…1.
    static func progress(of lesson: Lesson, at now: Date) -> Double {
        let total = lesson.end.timeIntervalSince(lesson.start)
        guard total > 0 else { return 0 }
        return min(max(now.timeIntervalSince(lesson.start) / total, 0), 1)
    }
}

/// Wykrywa nowe zmiany w planie (do powiadomień) — porównuje po dniu, numerze lekcji i grupie.
enum ChangeDetector {
    static func slotKey(_ lesson: Lesson) -> String {
        "\(lesson.dayKey)#\(lesson.lessonNo)#\(lesson.group ?? "")"
    }

    /// Przyszłe lekcje ze zmianą, której nie było w poprzednim planie.
    static func newChanges(previous: [Lesson], current: [Lesson], now: Date) -> [Lesson] {
        guard !previous.isEmpty else { return [] } // pierwsze pobranie — nic nie ogłaszamy
        let old = Dictionary(previous.map { (slotKey($0), $0) }, uniquingKeysWith: { first, _ in first })
        return current.filter { lesson in
            guard lesson.hasChange, lesson.end > now else { return false }
            guard let before = old[slotKey(lesson)] else { return true }
            return before.status != lesson.status || before.subject != lesson.subject || before.classroom != lesson.classroom
        }
    }

    static func describe(_ lesson: Lesson) -> (title: String, body: String) {
        let day = lesson.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let place = lesson.classroom.map { ", " + String(localized: "sala \($0)") } ?? ""
        switch lesson.status {
        case .canceled:
            return (String(localized: "Odwołana lekcja"), String(localized: "\(day), \(lesson.lessonNo). lekcja: \(lesson.subject)"))
        case let .substitution(originalSubject, originalTeacher):
            var body = String(localized: "\(day), \(lesson.lessonNo). lekcja: \(lesson.subject)") + place
            if let originalSubject { body += " " + String(localized: "(zamiast: \(originalSubject))") }
            if let teacher = lesson.teacher { body += " — \(teacher)" }
            if originalSubject == nil, let originalTeacher { body += " " + String(localized: "za \(originalTeacher)") }
            return (String(localized: "Zastępstwo"), body)
        case let .roomChange(originalClassroom):
            let from = originalClassroom.map { " " + String(localized: "(było: \($0))") } ?? ""
            return (String(localized: "Zmiana sali"), String(localized: "\(day), \(lesson.lessonNo). lekcja: \(lesson.subject)") + place + from)
        case .normal:
            return (lesson.subject, day)
        }
    }
}
