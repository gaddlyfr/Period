import UserNotifications
import XCTest
@testable import Period

final class SchoolDataTests: XCTestCase {
    func testKindClassification() {
        XCTAssertEqual(SchoolEvent.Kind.classify("Sprawdzian"), .test)
        XCTAssertEqual(SchoolEvent.Kind.classify("praca klasowa"), .test)
        XCTAssertEqual(SchoolEvent.Kind.classify("Kartkówka"), .quiz)
        XCTAssertEqual(SchoolEvent.Kind.classify("zadanie domowe"), .homework)
        XCTAssertEqual(SchoolEvent.Kind.classify("wycieczka"), .other)
        XCTAssertEqual(SchoolEvent.Kind.classify(nil), .other)
    }

    func testPlainTextAndBase64() {
        XCTAssertEqual(SchoolDataParser.plainText("<p>Ala&nbsp;ma <b>kota</b></p><br/>i psa"), "Ala ma kota\ni psa")
        XCTAssertEqual(SchoolDataParser.decodeBase64(Data("Cześć".utf8).base64EncodedString()), "Cześć")
        XCTAssertEqual(SchoolDataParser.decodeBase64("zwykły tekst"), "zwykły tekst")
    }

    private func event(_ id: String, _ day: String, _ kind: SchoolEvent.Kind) -> SchoolEvent {
        SchoolEvent(id: id, dayKey: day, lessonNo: 1, subject: "Fizyka", category: kind == .test ? "sprawdzian" : nil, kind: kind, content: "", addedAt: nil)
    }

    func testNewItemsAndUpcoming() {
        var old = SchoolData()
        old.events = [event("1", "2026-12-15", .test)]
        old.fetchedAt = Date()
        var new = old
        new.events.append(event("2", "2026-12-16", .quiz))
        new.messages = [LibrusMessage(id: "m", sender: "A", topic: "T", preview: "", date: nil, isRead: false, hasAttachment: false)]
        let news = SchoolData.newItems(previous: old, current: new)
        XCTAssertEqual(news.events.map(\.id), ["2"])
        XCTAssertEqual(news.messages.count, 1)
        // Pierwsze pobranie niczego nie ogłasza.
        XCTAssertTrue(SchoolData.newItems(previous: SchoolData(), current: new).events.isEmpty)

        let now = SchoolCalendar.date(dayKey: "2026-12-15", time: "10:00")!
        new.events.append(event("3", "2026-12-01", .test)) // przeszłość
        new.events.append(event("4", "2026-12-17", .homework))
        XCTAssertEqual(new.upcomingAssessments(from: now).map(\.id), ["1", "2"])
        XCTAssertEqual(new.upcoming(from: now).map(\.id), ["1", "2", "4"])
    }

    func testEveningRequestsGroupByDay() {
        let now = SchoolCalendar.date(dayKey: "2026-12-14", time: "12:00")!
        let events = [event("1", "2026-12-15", .test), event("2", "2026-12-15", .quiz), event("3", "2026-12-16", .homework),
                      event("4", "2026-12-14", .test)] // dziś — wieczór już był wczoraj
        let requests = Notifier.eveningRequests(events: events, hour: 19, now: now)
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests.first?.identifier, "period.evening.2026-12-15")
        let trigger = requests.first?.trigger as? UNCalendarNotificationTrigger
        XCTAssertEqual(trigger?.dateComponents.day, 14)
        XCTAssertEqual(trigger?.dateComponents.hour, 19)
    }

    private func lesson(_ subject: String, day: String, start: String) -> Lesson {
        Lesson(dayKey: day, lessonNo: 1, start: SchoolCalendar.date(dayKey: day, time: start)!,
               end: SchoolCalendar.date(dayKey: day, time: start)!.addingTimeInterval(2700),
               subject: subject, teacher: nil, classroom: nil, status: .normal, note: nil)
    }

    func testNotesApplyAndReminders() {
        let math = lesson("Matematyka", day: "2026-12-15", start: "08:00")
        let mathLater = lesson("Matematyka", day: "2026-12-16", start: "08:00")
        let always = LessonNote(subject: "matematyka", text: "kalkulator")
        let once = LessonNote(subject: "Matematyka", text: "cyrkiel", dayKey: "2026-12-15")
        XCTAssertTrue(always.applies(to: math) && always.applies(to: mathLater))
        XCTAssertTrue(once.applies(to: math))
        XCTAssertFalse(once.applies(to: mathLater))

        let now = SchoolCalendar.date(dayKey: "2026-12-15", time: "07:00")!
        let reminders = Notifier.noteReminders(lessons: [math, mathLater], notes: [always, once], now: now)
        XCTAssertEqual(reminders.count, 1) // 16.12 jest poza 24 h
        XCTAssertEqual(reminders.first?.1, ["kalkulator", "cyrkiel"])

        XCTAssertEqual(NotesStore.pruned([always, once], today: "2026-12-16").map(\.text), ["kalkulator"])
    }

    func testNotesStoreRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "PeriodNotes-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = NotesStore(directory: dir)
        store.save([LessonNote(subject: "Fizyka", text: "linijka")])
        XCTAssertEqual(store.load().map(\.text), ["linijka"])
        let perms = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)[.posixPermissions] as? Int
        XCTAssertEqual(perms, 0o600)
    }

    func testDemoSchoolData() async {
        let data = await DemoTimetable().fetchSchoolData()
        XCTAssertFalse(data.events.isEmpty)
        XCTAssertTrue(data.events.contains { $0.kind == .test })
        XCTAssertEqual(data.unreadMessages, 1)
    }
}
