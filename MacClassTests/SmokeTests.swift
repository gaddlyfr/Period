import XCTest
@testable import MacClass

final class SmokeTests: XCTestCase {
    func testWeekStartIsMonday() {
        let wednesday = SchoolCalendar.date(fromDayKey: "2026-12-09")!
        XCTAssertEqual(SchoolCalendar.dayKey(SchoolCalendar.weekStart(for: wednesday)), "2026-12-07")
    }
}
