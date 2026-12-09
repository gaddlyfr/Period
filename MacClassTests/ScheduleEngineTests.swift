import XCTest
@testable import MacClass

final class ScheduleEngineTests: XCTestCase {
    private func lesson(_ day: String, _ no: Int, _ from: String, _ to: String, _ subject: String, status: Lesson.Status = .normal, room: String? = "12") -> Lesson {
        Lesson(dayKey: day, lessonNo: no, start: SchoolCalendar.date(dayKey: day, time: from)!, end: SchoolCalendar.date(dayKey: day, time: to)!,
               subject: subject, teacher: "Anna Nowak", classroom: room, status: status, note: nil)
    }

    private func at(_ day: String, _ time: String) -> Date { SchoolCalendar.date(dayKey: day, time: time)! }

    private lazy var plan: [Lesson] = [
        lesson("2026-12-09", 1, "08:00", "08:45", "Matematyka"),
        lesson("2026-12-09", 2, "08:55", "09:40", "Fizyka", status: .canceled),
        lesson("2026-12-09", 3, "09:50", "10:35", "Chemia"),
        lesson("2026-12-10", 1, "08:00", "08:45", "Biologia"),
    ]

    func testDuringLesson() {
        XCTAssertEqual(ScheduleEngine.status(at: at("2026-12-09", "08:30"), lessons: plan), .lesson(plan[0], endsAt: plan[0].end))
        XCTAssertEqual(ScheduleEngine.progress(of: plan[0], at: at("2026-12-09", "08:15")), 1.0 / 3, accuracy: 0.001)
    }

    func testBreakSkipsCanceledLesson() {
        // Fizyka odwołana → podczas „przerwy” następna jest Chemia.
        XCTAssertEqual(ScheduleEngine.status(at: at("2026-12-09", "09:00"), lessons: plan), .breakTime(next: plan[2]))
    }

    func testBeforeSchoolAndDayOver() {
        XCTAssertEqual(ScheduleEngine.status(at: at("2026-12-09", "07:30"), lessons: plan), .beforeSchool(next: plan[0]))
        XCTAssertEqual(ScheduleEngine.status(at: at("2026-12-09", "12:00"), lessons: plan), .dayOver(next: plan[3]))
        XCTAssertEqual(ScheduleEngine.status(at: at("2026-12-10", "09:00"), lessons: plan), .dayOver(next: nil))
        XCTAssertEqual(ScheduleEngine.status(at: Date(), lessons: []), .noLessons)
    }

    func testMenuTitles() {
        let now = at("2026-12-09", "08:33")
        XCTAssertEqual(ScheduleEngine.menuTitle(for: .lesson(plan[0], endsAt: plan[0].end), now: now), "Matematyka · 12 min")
        XCTAssertEqual(ScheduleEngine.menuTitle(for: .breakTime(next: plan[2]), now: at("2026-12-09", "09:45")), "Przerwa → Chemia za 5 min")
        XCTAssertEqual(ScheduleEngine.menuTitle(for: .beforeSchool(next: plan[0]), now: at("2026-12-09", "07:40")), "Matematyka za 20 min")
        XCTAssertEqual(ScheduleEngine.menuTitle(for: .beforeSchool(next: plan[0]), now: at("2026-12-09", "06:00")), "Matematyka 08:00")
        XCTAssertEqual(ScheduleEngine.menuTitle(for: .dayOver(next: nil), now: now), "")
        let long = lesson("2026-12-09", 1, "08:00", "08:45", "Wiedza o społeczeństwie")
        XCTAssertEqual(ScheduleEngine.menuTitle(for: .lesson(long, endsAt: long.end), now: now), "Wiedza o społec… · 12 min")
        XCTAssertEqual(ScheduleEngine.minutesText(until: at("2026-12-09", "10:05"), from: at("2026-12-09", "08:00")), "2 h 05 min")
    }

    func testLessonsOfDaySorted() {
        XCTAssertEqual(ScheduleEngine.lessons(on: "2026-12-09", from: plan.reversed()).map(\.lessonNo), [1, 2, 3])
    }
}

final class ChangeDetectorTests: XCTestCase {
    private func lesson(_ no: Int, _ subject: String, _ status: Lesson.Status, room: String? = "12", day: String = "2099-01-05") -> Lesson {
        Lesson(dayKey: day, lessonNo: no, start: SchoolCalendar.date(dayKey: day, time: "08:00")!,
               end: SchoolCalendar.date(dayKey: day, time: "08:45")!, subject: subject, teacher: nil, classroom: room, status: status, note: nil)
    }

    func testDetectsOnlyNewFutureChanges() {
        let before = [lesson(1, "Matematyka", .normal), lesson(2, "Fizyka", .canceled), lesson(3, "Chemia", .normal)]
        let after = [
            lesson(1, "Biologia", .substitution(originalSubject: "Matematyka", originalTeacher: nil)), // nowe zastępstwo
            lesson(2, "Fizyka", .canceled),                                                            // bez zmian
            lesson(3, "Chemia", .roomChange(originalClassroom: "12"), room: "Aula"),                   // nowa zmiana sali
            lesson(4, "Historia", .canceled, day: "2000-01-03"),                                        // przeszłość
        ]
        let changes = ChangeDetector.newChanges(previous: before, current: after, now: Date())
        XCTAssertEqual(changes.map(\.lessonNo), [1, 3])
    }

    func testFirstFetchAnnouncesNothing() {
        XCTAssertTrue(ChangeDetector.newChanges(previous: [], current: [lesson(1, "X", .canceled)], now: Date()).isEmpty)
    }

    func testDescriptions() {
        let substitution = ChangeDetector.describe(lesson(1, "Biologia", .substitution(originalSubject: "Matematyka", originalTeacher: nil)))
        XCTAssertEqual(substitution.title, "Zastępstwo")
        XCTAssertTrue(substitution.body.contains("Biologia"))
        XCTAssertTrue(substitution.body.contains("zamiast: Matematyka"))
        XCTAssertEqual(ChangeDetector.describe(lesson(2, "Fizyka", .canceled)).title, "Odwołana lekcja")
    }
}

final class DemoAndStorageTests: XCTestCase {
    func testDemoHasCurrentWeekChanges() async throws {
        let now = Date()
        let monday = SchoolCalendar.weekStart(for: now)
        let next = SchoolCalendar.calendar.date(byAdding: .day, value: 7, to: monday)!
        let lessons = try await DemoTimetable(reference: now).fetchLessons(weekStarts: [monday, next])
        XCTAssertEqual(Set(lessons.map(\.dayKey)).count, 10, "Pn–Pt w dwóch tygodniach")
        let changes = lessons.filter(\.hasChange)
        XCTAssertEqual(changes.count, 4)
        XCTAssertTrue(changes.allSatisfy { SchoolCalendar.weekStart(for: $0.start) == monday }, "Zmiany tylko w bieżącym tygodniu")
    }

    func testCacheRoundTripAndPermissions() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MacClassTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = TimetableCache(directory: directory)
        XCTAssertNil(cache.load())
        let lesson = Lesson(dayKey: "2026-12-09", lessonNo: 1, start: Date(timeIntervalSince1970: 1_000_000), end: Date(timeIntervalSince1970: 1_002_700),
                            subject: "Matematyka", teacher: nil, classroom: "12", status: .substitution(originalSubject: "Fizyka", originalTeacher: nil), note: nil)
        cache.save(.init(lessons: [lesson], fetchedAt: Date(timeIntervalSince1970: 2_000_000), isDemo: false))
        XCTAssertEqual(cache.load()?.lessons, [lesson])
        let permissions = try FileManager.default.attributesOfItem(atPath: cache.fileURL.path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions, 0o600)
        cache.clear()
        XCTAssertNil(cache.load())
    }

    func testKeychainRoundTrip() throws {
        let store = KeychainStore(service: "com.local.macclass.tests.\(UUID().uuidString)")
        defer { store.delete() }
        XCTAssertNil(store.load())
        try store.save(LibrusCredentials(login: "1234567u", password: "zażółć"))
        XCTAssertEqual(store.load(), LibrusCredentials(login: "1234567u", password: "zażółć"))
        try store.save(LibrusCredentials(login: "inny", password: "nowe"))
        XCTAssertEqual(store.load()?.login, "inny", "Zapis nadpisuje poprzednie dane")
        store.delete()
        XCTAssertNil(store.load())
    }
}

@MainActor
final class RememberLoginTests: XCTestCase {
    private func makeModel(_ keychain: KeychainStore, _ defaults: UserDefaults) -> AppModel {
        let dir = FileManager.default.temporaryDirectory.appending(path: "MacClassRemember-\(UUID().uuidString)")
        return AppModel(keychain: keychain, cache: TimetableCache(directory: dir), defaults: defaults)
    }

    func testSavedCredentialsLogInAutomaticallyOnLaunch() throws {
        let keychain = KeychainStore(service: "com.local.macclass.tests.\(UUID().uuidString)")
        defer { keychain.delete() }
        let suite = "MacClassRemember-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(makeModel(keychain, defaults).mode, .needsLogin)
        try keychain.save(LibrusCredentials(login: "1234567u", password: "hasło"))
        XCTAssertEqual(keychain.storedLogin(), "1234567u", "Login czytany bez hasła")
        let model = makeModel(keychain, defaults)
        XCTAssertEqual(model.mode, .librus(login: "1234567u"), "Po uruchomieniu od razu tryb Librus — bez formularza")
        XCTAssertTrue(model.rememberPassword)
        XCTAssertTrue(model.isPasswordStored)
        XCTAssertEqual(model.savedLogin, "1234567u")
    }

    func testTurningOffRememberRemovesPasswordFromKeychain() throws {
        let keychain = KeychainStore(service: "com.local.macclass.tests.\(UUID().uuidString)")
        defer { keychain.delete() }
        let suite = "MacClassRemember-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try keychain.save(LibrusCredentials(login: "1234567u", password: "hasło"))

        let model = makeModel(keychain, defaults)
        model.setRememberPassword(false)
        XCTAssertNil(keychain.load(), "Hasło usunięte z Pęku kluczy")
        XCTAssertFalse(model.isPasswordStored)
        XCTAssertFalse(makeModel(keychain, defaults).rememberPassword, "Wybór zapamiętany")
        model.logout()
        XCTAssertNil(model.savedLogin)
    }
}
