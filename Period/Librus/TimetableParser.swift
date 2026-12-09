import Foundation

/// Parsuje odpowiedzi bramki Librus Synergia (`gateway/api/2.0`).
/// API jest nieoficjalne, więc parser jest tolerancyjny: identyfikatory jako tekst lub liczba,
/// nazwy wbudowane w lekcję albo tylko w słownikach, brakujące pola.
enum TimetableParser {
    /// Słowniki: Id → nazwa.
    struct Lookups: Codable, Equatable, Sendable {
        var subjects: [String: String] = [:]
        var teachers: [String: String] = [:]
        var classrooms: [String: String] = [:]
        var groups: [String: String] = [:]
    }

    enum ParseError: LocalizedError, Equatable {
        case invalidJSON
        case missingKey(String)

        var errorDescription: String? {
            switch self {
            case .invalidJSON: String(localized: "Librus zwrócił nieprawidłowe dane.")
            case let .missingKey(key): String(localized: "W odpowiedzi Librusa brakuje pola „\(key)”.")
            }
        }
    }

    // MARK: Słowniki

    static func parseSubjects(_ data: Data) throws -> [String: String] {
        try parseList(data, key: "Subjects") { item in
            string(item["Name"]) ?? string(item["Short"])
        }
    }

    static func parseTeachers(_ data: Data) throws -> [String: String] {
        try parseList(data, key: "Users") { item in
            let name = [string(item["FirstName"]), string(item["LastName"])]
                .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            return name.isEmpty ? nil : name
        }
    }

    static func parseClassrooms(_ data: Data) throws -> [String: String] {
        try parseList(data, key: "Classrooms") { item in
            string(item["Symbol"]) ?? string(item["Name"])
        }
    }

    static func parseVirtualClasses(_ data: Data) throws -> [String: String] {
        try parseList(data, key: "VirtualClasses") { item in
            string(item["Name"]) ?? string(item["Symbol"])
        }
    }

    private static func parseList(_ data: Data, key: String, name: ([String: Any]) -> String?) throws -> [String: String] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ParseError.invalidJSON }
        guard let items = root[key] as? [[String: Any]] else { throw ParseError.missingKey(key) }
        var result: [String: String] = [:]
        for item in items {
            if let id = string(item["Id"]), let value = name(item) {
                result[id] = value
            }
        }
        return result
    }

    // MARK: Plan tygodnia

    /// `Timetables?weekStart=…` → lekcje posortowane wg dnia i numeru lekcji.
    static func parseTimetable(_ data: Data, lookups: Lookups) throws -> [Lesson] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ParseError.invalidJSON }
        guard let days = root["Timetable"] as? [String: Any] else { throw ParseError.missingKey("Timetable") }

        var lessons: [Lesson] = []
        for (dayKey, value) in days {
            guard let slots = value as? [Any] else { continue }
            for slot in slots {
                // Slot to lista lekcji (kilka przy podziale na grupy); pusty slot = [].
                let entries: [[String: Any]]
                if let list = slot as? [[String: Any]] {
                    entries = list
                } else if let single = slot as? [String: Any] {
                    entries = [single]
                } else {
                    continue
                }
                for entry in entries {
                    if let lesson = parseLesson(entry, dayKey: dayKey, lookups: lookups) {
                        lessons.append(lesson)
                    }
                }
            }
        }
        return lessons.sorted { ($0.dayKey, $0.lessonNo, $0.start) < ($1.dayKey, $1.lessonNo, $1.start) }
    }

    static func parseLesson(_ entry: [String: Any], dayKey: String, lookups: Lookups) -> Lesson? {
        guard let lessonNo = int(entry["LessonNo"]),
              let hourFrom = string(entry["HourFrom"]), let hourTo = string(entry["HourTo"]),
              let start = SchoolCalendar.date(dayKey: dayKey, time: hourFrom),
              let end = SchoolCalendar.date(dayKey: dayKey, time: hourTo) else { return nil }

        let subject = name(of: entry["Subject"], in: lookups.subjects, inlineKeys: ["Name", "Short"])
            ?? String(localized: "Lekcja")
        let teacher = teacherName(entry["Teacher"], lookups: lookups)
        let classroom = name(of: entry["Classroom"], in: lookups.classrooms, inlineKeys: ["Symbol", "Name"])
        let group = name(of: entry["VirtualClass"], in: lookups.groups, inlineKeys: ["Name"])
            ?? string(entry["VirtualClassName"])
        let note = string(entry["SubstitutionNote"])?.trimmingCharacters(in: .whitespacesAndNewlines)

        let status: Lesson.Status
        if bool(entry["IsCanceled"]) || bool(entry["IsCancelled"]) {
            status = .canceled
        } else if bool(entry["IsSubstitutionClass"]) {
            let originalSubject = name(of: entry["OrgSubject"], in: lookups.subjects, inlineKeys: ["Name", "Short"])
            let originalTeacher = teacherName(entry["OrgTeacher"], lookups: lookups)
            let originalClassroom = name(of: entry["OrgClassroom"], in: lookups.classrooms, inlineKeys: ["Symbol", "Name"])
            let sameLesson = (originalSubject == nil || originalSubject == subject)
                && (originalTeacher == nil || originalTeacher == teacher)
            if sameLesson, let originalClassroom, originalClassroom != classroom {
                status = .roomChange(originalClassroom: originalClassroom)
            } else {
                status = .substitution(
                    originalSubject: originalSubject == subject ? nil : originalSubject,
                    originalTeacher: originalTeacher == teacher ? nil : originalTeacher
                )
            }
        } else {
            status = .normal
        }

        return Lesson(
            dayKey: dayKey,
            lessonNo: lessonNo,
            start: start,
            end: end,
            subject: subject,
            teacher: teacher,
            classroom: classroom,
            status: status,
            note: note?.isEmpty == true ? nil : note,
            group: group
        )
    }

    private static func teacherName(_ value: Any?, lookups: Lookups) -> String? {
        if let dict = value as? [String: Any] {
            let inline = [string(dict["FirstName"]), string(dict["LastName"])].compactMap { $0 }.joined(separator: " ")
            if !inline.trimmingCharacters(in: .whitespaces).isEmpty { return inline }
        }
        return name(of: value, in: lookups.teachers, inlineKeys: [])
    }

    /// Nazwa z obiektu `{ "Id": …, "Name": … }` albo ze słownika po Id.
    private static func name(of value: Any?, in lookup: [String: String], inlineKeys: [String]) -> String? {
        guard let dict = value as? [String: Any] else { return nil }
        for key in inlineKeys {
            if let inline = string(dict[key]), !inline.isEmpty { return inline }
        }
        if let id = string(dict["Id"]) { return lookup[id] }
        return nil
    }

    // MARK: Pomocnicze typy JSON

    static func string(_ value: Any?) -> String? {
        switch value {
        case let string as String: return string
        case let number as NSNumber: return number.stringValue
        default: return nil
        }
    }

    static func int(_ value: Any?) -> Int? {
        switch value {
        case let number as NSNumber: return number.intValue
        case let string as String: return Int(string.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    static func bool(_ value: Any?) -> Bool {
        switch value {
        case let number as NSNumber: return number.boolValue
        case let string as String: return ["true", "1"].contains(string.lowercased())
        default: return false
        }
    }
}
