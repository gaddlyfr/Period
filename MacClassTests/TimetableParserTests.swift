import XCTest
@testable import MacClass

final class TimetableParserTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }

    private func lookups() throws -> TimetableParser.Lookups {
        var lookups = TimetableParser.Lookups()
        lookups.subjects = try TimetableParser.parseSubjects(fixture("subjects"))
        lookups.teachers = try TimetableParser.parseTeachers(fixture("users"))
        lookups.classrooms = try TimetableParser.parseClassrooms(fixture("classrooms"))
        lookups.groups = ["900": "gr. 1", "901": "gr. 2"]
        return lookups
    }

    func testLookupsHandleMixedIdTypesAndMissingNames() throws {
        let lookups = try lookups()
        XCTAssertEqual(lookups.subjects["10"], "Matematyka", "Id liczbowe → klucz tekstowy")
        XCTAssertEqual(lookups.subjects["14"], "wf", "Brak Name → Short")
        XCTAssertEqual(lookups.teachers["102"], "Kowalski", "FirstName = null")
        XCTAssertNil(lookups.teachers["105"], "Puste imię i nazwisko pomijane")
        XCTAssertEqual(lookups.classrooms["5"], "12", "Symbol ma pierwszeństwo przed Name")
        XCTAssertEqual(lookups.classrooms["8"], "Sala 8")
    }

    func testParsesWeekWithChanges() throws {
        let lessons = try TimetableParser.parseTimetable(fixture("timetable_ids"), lookups: lookups())
        XCTAssertEqual(lessons.count, 7, "Puste sloty pominięte, dwie grupy = dwie lekcje")

        let monday = lessons.filter { $0.dayKey == "2026-12-07" }
        XCTAssertEqual(monday.map(\.subject), ["Matematyka", "Fizyka", "Informatyka", "Język niemiecki"])
        XCTAssertEqual(monday[0].teacher, "Anna Nowak")
        XCTAssertEqual(monday[0].classroom, "12")
        XCTAssertEqual(monday[0].status, .normal)
        XCTAssertEqual(monday[1].status, .canceled)
        XCTAssertEqual(monday[2].group, "gr. 1")
        XCTAssertEqual(monday[3].group, "gr. 2")

        let start = try XCTUnwrap(SchoolCalendar.date(dayKey: "2026-12-07", time: "08:00"))
        XCTAssertEqual(monday[0].start, start)
        XCTAssertEqual(monday[0].end.timeIntervalSince(monday[0].start), 45 * 60)

        let tuesday = lessons.filter { $0.dayKey == "2026-12-08" }
        // Inny przedmiot i nauczyciel → zastępstwo; notatka przycięta; brak sali.
        XCTAssertEqual(tuesday[0].status, .substitution(originalSubject: "Fizyka", originalTeacher: "Piotr Zieliński"))
        XCTAssertEqual(tuesday[0].teacher, "Katarzyna Wójcik")
        XCTAssertNil(tuesday[0].classroom)
        XCTAssertEqual(tuesday[0].note, "Wycieczka")
        // Ten sam przedmiot i nauczyciel, inna sala → zmiana sali.
        XCTAssertEqual(tuesday[1].status, .roomChange(originalClassroom: "12"))
        XCTAssertEqual(tuesday[1].classroom, "Aula")
        // Ten sam przedmiot, inny nauczyciel → zastępstwo bez „zamiast”.
        XCTAssertEqual(tuesday[2].status, .substitution(originalSubject: nil, originalTeacher: "Kowalski"))
    }

    func testInlineNamesSingleObjectSlotsAndBadEntries() throws {
        let lessons = try TimetableParser.parseTimetable(fixture("timetable_inline"), lookups: .init())
        XCTAssertEqual(lessons.count, 2, "Lekcja bez HourFrom jest pomijana")
        XCTAssertEqual(lessons[0].subject, "Chemia")
        XCTAssertEqual(lessons[0].teacher, "Katarzyna Wójcik")
        XCTAssertEqual(lessons[0].classroom, "27")
        XCTAssertEqual(lessons[0].status, .normal, "\"false\" jako tekst")
        XCTAssertEqual(lessons[1].subject, "Lekcja", "Nieznany przedmiot → nazwa zastępcza")
        XCTAssertEqual(lessons[1].status, .canceled, "Pisownia IsCancelled też obsłużona")
    }

    func testInvalidResponses() {
        XCTAssertThrowsError(try TimetableParser.parseTimetable(Data("<html>".utf8), lookups: .init())) {
            XCTAssertEqual($0 as? TimetableParser.ParseError, .invalidJSON)
        }
        XCTAssertThrowsError(try TimetableParser.parseTimetable(Data(#"{"Code":"Forbidden"}"#.utf8), lookups: .init())) {
            XCTAssertEqual($0 as? TimetableParser.ParseError, .missingKey("Timetable"))
        }
        XCTAssertThrowsError(try TimetableParser.parseSubjects(Data(#"{"Other":[]}"#.utf8)))
    }
}

final class LoginHelpersTests: XCTestCase {
    func testLoginResponseParsing() {
        XCTAssertEqual(LoginResponse.parse(Data(#"{"status":"ok","goTo":"/OAuth/Authorization/2FA?client_id=46"}"#.utf8)),
                       .accepted(goTo: "/OAuth/Authorization/2FA?client_id=46"))
        XCTAssertEqual(LoginResponse.parse(Data(#"{"status":"error","errors":[{"message":"Nieprawidłowy login lub hasło"}]}"#.utf8)),
                       .rejected(message: "Nieprawidłowy login lub hasło"))
        XCTAssertEqual(LoginResponse.parse(Data(#"{"status":"ok"}"#.utf8)), .rejected(message: nil), "ok bez goTo = odrzucone")
        XCTAssertEqual(LoginResponse.parse(Data("<html>".utf8)), .rejected(message: nil))
    }

    func testFormEncodingEscapesPolishAndSpecialCharacters() {
        let body = String(decoding: LibrusClient.formEncode(["login": "jan.kowalski", "pass": "zażółć&= +1"]), as: UTF8.self)
        XCTAssertEqual(body, "login=jan.kowalski&pass=za%C5%BC%C3%B3%C5%82%C4%87%26%3D%20%2B1")
    }

    func testCaptchaDetection() {
        XCTAssertTrue(LibrusClient.containsCaptcha(Data(#"<div class="g-recaptcha" data-sitekey="x">"#.utf8)))
        XCTAssertFalse(LibrusClient.containsCaptcha(Data(#"{"status":"ok"}"#.utf8)))
    }
}
