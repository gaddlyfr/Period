import Foundation

/// Jedna lekcja w planie (po uwzględnieniu zmian z Librusa).
struct Lesson: Codable, Hashable, Identifiable, Sendable {
    enum Status: Codable, Hashable, Sendable {
        case normal
        /// Lekcja odwołana.
        case canceled
        /// Zastępstwo — opcjonalnie z oryginalnym przedmiotem i nauczycielem.
        case substitution(originalSubject: String?, originalTeacher: String?)
        /// Ta sama lekcja, inna sala.
        case roomChange(originalClassroom: String?)
    }

    var id: String { "\(dayKey)#\(lessonNo)#\(subject)#\(group ?? "")" }

    /// Dzień w formacie YYYY-MM-DD (strefa czasowa szkoły = lokalna).
    let dayKey: String
    let lessonNo: Int
    let start: Date
    let end: Date
    let subject: String
    let teacher: String?
    let classroom: String?
    let status: Status
    let note: String?
    /// Nazwa grupy przy lekcjach dzielonych.
    var group: String?

    var isCanceled: Bool { status == .canceled }

    var hasChange: Bool { status != .normal }
}

/// Formatowanie i obliczenia dat planu — zawsze w kalendarzu lokalnym.
enum SchoolCalendar {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.firstWeekday = 2 // poniedziałek
        return calendar
    }

    static func dayKey(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func date(fromDayKey key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// Data z dnia (YYYY-MM-DD) i godziny „HH:mm”.
    static func date(dayKey: String, time: String) -> Date? {
        guard let day = date(fromDayKey: dayKey) else { return nil }
        let parts = time.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        return calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
    }

    /// Poniedziałek tygodnia, w którym leży data.
    static func weekStart(for date: Date) -> Date {
        let cal = calendar
        let startOfDay = cal.startOfDay(for: date)
        let weekday = cal.component(.weekday, from: startOfDay) // 1 = niedziela
        let offset = (weekday + 5) % 7
        return cal.date(byAdding: .day, value: -offset, to: startOfDay) ?? startOfDay
    }
}
