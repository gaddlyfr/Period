import Foundation

/// Odliczanie do końca lekcji, weekendu, świąt, ferii i wakacji (polski kalendarz szkolny).
struct Countdown: Identifiable, Equatable {
    enum Kind: String { case endOfDay, weekend, christmas, winterBreak, summer }

    var id: String { kind.rawValue }
    let kind: Kind
    let target: Date

    var title: String {
        switch kind {
        case .endOfDay: String(localized: "Koniec lekcji")
        case .weekend: String(localized: "Weekend")
        case .christmas: String(localized: "Przerwa świąteczna")
        case .winterBreak: String(localized: "Ferie zimowe")
        case .summer: String(localized: "Wakacje")
        }
    }

    var symbol: String {
        switch kind {
        case .endOfDay: "figure.walk.departure"
        case .weekend: "sofa.fill"
        case .christmas: "gift.fill"
        case .winterBreak: "snowflake"
        case .summer: "sun.max.fill"
        }
    }
}

enum Countdowns {
    /// Wszystkie aktualne odliczania, od najbliższego.
    static func all(lessons: [Lesson], now: Date, winterBreakStart: Date?, calendar: Calendar = SchoolCalendar.calendar) -> [Countdown] {
        var result: [Countdown] = []
        if let end = endOfSchoolDay(lessons: lessons, now: now, calendar: calendar) {
            result.append(Countdown(kind: .endOfDay, target: end))
        }
        if let weekend = weekend(lessons: lessons, now: now, calendar: calendar) {
            result.append(Countdown(kind: .weekend, target: weekend))
        }
        if let christmas = christmasBreak(now: now, calendar: calendar) {
            result.append(Countdown(kind: .christmas, target: christmas))
        }
        if let winterBreakStart, winterBreakStart > now {
            result.append(Countdown(kind: .winterBreak, target: calendar.startOfDay(for: winterBreakStart)))
        }
        if let summer = summerHolidays(now: now, calendar: calendar) {
            result.append(Countdown(kind: .summer, target: summer))
        }
        return result.sorted { $0.target < $1.target }
    }

    /// Koniec ostatniej nieodwołanej lekcji dzisiaj (nil, gdy lekcje już się skończyły lub ich nie ma).
    static func endOfSchoolDay(lessons: [Lesson], now: Date, calendar: Calendar) -> Date? {
        let today = SchoolCalendar.dayKey(now)
        guard let end = lessons.filter({ $0.dayKey == today && !$0.isCanceled }).map(\.end).max(), end > now else { return nil }
        return end
    }

    /// Koniec lekcji w ostatnim dniu nauki tego tygodnia (z planu), a bez planu — piątek 15:00. W weekend: nil.
    static func weekend(lessons: [Lesson], now: Date, calendar: Calendar) -> Date? {
        let weekday = calendar.component(.weekday, from: now) // 1 = niedziela, 7 = sobota
        guard weekday != 1, weekday != 7 else { return nil }
        let monday = SchoolCalendar.weekStart(for: now)
        guard let saturday = calendar.date(byAdding: .day, value: 5, to: monday) else { return nil }
        let thisWeek = lessons.filter { !$0.isCanceled && $0.start >= monday && $0.start < saturday }
        if let lastEnd = thisWeek.map(\.end).max() {
            return lastEnd > now ? lastEnd : nil
        }
        guard let friday = calendar.date(byAdding: .day, value: 4, to: monday),
              let fallback = calendar.date(bySettingHour: 15, minute: 0, second: 0, of: friday) else { return nil }
        return fallback > now ? fallback : nil
    }

    /// Zimowa przerwa świąteczna: od 23 grudnia (w jej trakcie — nil).
    static func christmasBreak(now: Date, calendar: Calendar) -> Date? {
        let year = calendar.component(.year, from: now)
        guard let start = calendar.date(from: DateComponents(year: year, month: 12, day: 23)) else { return nil }
        if now >= start { // 23–31 grudnia trwa przerwa; od 1 stycznia liczymy do kolejnych świąt
            return nil
        }
        return start
    }

    /// Wakacje: dzień po ostatnim piątku czerwca (zakończenie roku szkolnego). W wakacje — nil.
    static func summerHolidays(now: Date, calendar: Calendar) -> Date? {
        let year = calendar.component(.year, from: now)
        guard let start = summerStart(year: year, calendar: calendar),
              let september = calendar.date(from: DateComponents(year: year, month: 9, day: 1)) else { return nil }
        if now < start { return start }
        if now < september { return nil } // trwają wakacje
        return summerStart(year: year + 1, calendar: calendar)
    }

    static func summerStart(year: Int, calendar: Calendar) -> Date? {
        guard let june30 = calendar.date(from: DateComponents(year: year, month: 6, day: 30)) else { return nil }
        let weekday = calendar.component(.weekday, from: june30) // piątek = 6
        let back = (weekday - 6 + 7) % 7
        guard let lastFriday = calendar.date(byAdding: .day, value: -back, to: june30) else { return nil }
        return calendar.date(byAdding: .day, value: 1, to: lastFriday)
    }

    /// „3 dni 4 h”, „5 h 12 min”, „12 min”.
    static func text(from now: Date, to target: Date) -> String {
        let minutes = max(0, Int((target.timeIntervalSince(now) / 60).rounded(.up)))
        let days = minutes / 1440, hours = (minutes % 1440) / 60, mins = minutes % 60
        if days >= 2 { return String(localized: "\(days) dni") }
        if days == 1 { return String(localized: "1 dzień \(hours) h") }
        if hours > 0 { return String(localized: "\(hours) h \(mins) min") }
        return String(localized: "\(mins) min")
    }
}
