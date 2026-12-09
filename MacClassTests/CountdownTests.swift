import XCTest
@testable import MacClass

final class CountdownTests: XCTestCase {
    private let calendar = SchoolCalendar.calendar

    private func at(_ day: String, _ time: String = "12:00") -> Date { SchoolCalendar.date(dayKey: day, time: time)! }

    private func lesson(_ day: String, _ no: Int, _ from: String, _ to: String, canceled: Bool = false) -> Lesson {
        Lesson(dayKey: day, lessonNo: no, start: at(day, from), end: at(day, to), subject: "X", teacher: nil, classroom: nil,
               status: canceled ? .canceled : .normal, note: nil)
    }

    func testSummerStartsAfterLastFridayOfJune() {
        // 2027: ostatni piątek czerwca = 25.06 → wakacje od soboty 26.06.
        XCTAssertEqual(SchoolCalendar.dayKey(Countdowns.summerStart(year: 2027, calendar: calendar)!), "2027-06-26")
        // 2028: 30.06 to piątek → wakacje od 1.07.
        XCTAssertEqual(SchoolCalendar.dayKey(Countdowns.summerStart(year: 2028, calendar: calendar)!), "2028-07-01")
        XCTAssertEqual(SchoolCalendar.dayKey(Countdowns.summerHolidays(now: at("2026-12-09"), calendar: calendar)!), "2027-06-26")
        XCTAssertNil(Countdowns.summerHolidays(now: at("2027-07-15"), calendar: calendar), "W wakacje nie odliczamy")
        XCTAssertEqual(SchoolCalendar.dayKey(Countdowns.summerHolidays(now: at("2027-09-02"), calendar: calendar)!), "2028-07-01")
    }

    func testChristmasBreak() {
        XCTAssertEqual(SchoolCalendar.dayKey(Countdowns.christmasBreak(now: at("2026-12-09"), calendar: calendar)!), "2026-12-23")
        XCTAssertNil(Countdowns.christmasBreak(now: at("2026-12-27"), calendar: calendar))
        XCTAssertEqual(SchoolCalendar.dayKey(Countdowns.christmasBreak(now: at("2027-01-05"), calendar: calendar)!), "2027-12-23")
    }

    func testEndOfDayAndWeekendFromPlan() {
        let plan = [
            lesson("2026-12-09", 1, "08:00", "08:45"), lesson("2026-12-09", 6, "13:40", "14:25"),
            lesson("2026-12-09", 7, "14:35", "15:20", canceled: true), // odwołana nie przedłuża dnia
            lesson("2026-12-11", 5, "11:50", "12:35"),                 // piątek kończy się wcześnie
        ]
        let now = at("2026-12-09", "10:00")
        XCTAssertEqual(Countdowns.endOfSchoolDay(lessons: plan, now: now, calendar: calendar), at("2026-12-09", "14:25"))
        XCTAssertNil(Countdowns.endOfSchoolDay(lessons: plan, now: at("2026-12-09", "16:00"), calendar: calendar))
        XCTAssertEqual(Countdowns.weekend(lessons: plan, now: now, calendar: calendar), at("2026-12-11", "12:35"))
        XCTAssertNil(Countdowns.weekend(lessons: plan, now: at("2026-12-12"), calendar: calendar), "W sobotę weekend trwa")
        XCTAssertEqual(Countdowns.weekend(lessons: [], now: now, calendar: calendar), at("2026-12-11", "15:00"), "Bez planu: piątek 15:00")
    }

    func testAllSortedAndWinterBreakOptional() {
        let now = at("2026-12-09", "10:00")
        let without = Countdowns.all(lessons: [], now: now, winterBreakStart: nil)
        XCTAssertEqual(without.map(\.kind), [.weekend, .christmas, .summer])
        let with = Countdowns.all(lessons: [], now: now, winterBreakStart: at("2027-01-18", "09:30"))
        XCTAssertEqual(with.map(\.kind), [.weekend, .christmas, .winterBreak, .summer])
        XCTAssertEqual(with.first { $0.kind == .winterBreak }?.target, calendar.startOfDay(for: at("2027-01-18")))
        XCTAssertFalse(Countdowns.all(lessons: [], now: now, winterBreakStart: at("2026-01-01")).contains { $0.kind == .winterBreak }, "Minione ferie znikają")
    }

    func testTextFormatting() {
        let now = at("2026-12-09", "10:00")
        XCTAssertEqual(Countdowns.text(from: now, to: now.addingTimeInterval(12 * 60)), "12 min")
        XCTAssertEqual(Countdowns.text(from: now, to: now.addingTimeInterval(5 * 3600 + 7 * 60)), "5 h 7 min")
        XCTAssertEqual(Countdowns.text(from: now, to: now.addingTimeInterval(30 * 3600)), "1 dzień 6 h")
        XCTAssertEqual(Countdowns.text(from: now, to: now.addingTimeInterval(14 * 86_400)), "14 dni")
    }
}
