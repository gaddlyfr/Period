import Foundation

/// Przykładowy plan na bieżący i następny tydzień — tryb demo (bez konta Librus) i podglądy.
struct DemoTimetable: TimetableProviding {
    static let bells: [(String, String)] = [
        ("08:00", "08:45"), ("08:55", "09:40"), ("09:50", "10:35"), ("10:55", "11:40"),
        ("11:50", "12:35"), ("12:45", "13:30"), ("13:40", "14:25"), ("14:35", "15:20"),
    ]

    static let week: [[(String, String, String)]] = [
        [("Matematyka", "Anna Nowak", "12"), ("Język polski", "Ewa Wiśniewska", "21"), ("Fizyka", "Piotr Zieliński", "31"),
         ("Język angielski", "Kate Smith", "5"), ("Historia", "Marek Lewandowski", "14"), ("Wychowanie fizyczne", "Tomasz Kamiński", "SG")],
        [("Informatyka", "Jan Kowalski", "33"), ("Informatyka", "Jan Kowalski", "33"), ("Matematyka", "Anna Nowak", "12"),
         ("Chemia", "Katarzyna Wójcik", "27"), ("Język polski", "Ewa Wiśniewska", "21"), ("Biologia", "Agnieszka Mazur", "26"), ("Geografia", "Paweł Krawczyk", "18")],
        [("Język angielski", "Kate Smith", "5"), ("Matematyka", "Anna Nowak", "12"), ("Fizyka", "Piotr Zieliński", "31"),
         ("Wiedza o społeczeństwie", "Marek Lewandowski", "14"), ("Język niemiecki", "Hans Müller", "8")],
        [("Język polski", "Ewa Wiśniewska", "21"), ("Język polski", "Ewa Wiśniewska", "21"), ("Matematyka", "Anna Nowak", "12"),
         ("Informatyka", "Jan Kowalski", "33"), ("Wychowanie fizyczne", "Tomasz Kamiński", "SG"), ("Religia", "ks. Adam Nowicki", "9")],
        [("Historia", "Marek Lewandowski", "14"), ("Biologia", "Agnieszka Mazur", "26"), ("Chemia", "Katarzyna Wójcik", "27"),
         ("Matematyka", "Anna Nowak", "12"), ("Godzina wychowawcza", "Anna Nowak", "12")],
    ]

    var reference = Date()

    func fetchLessons(weekStarts: [Date]) async throws -> [Lesson] {
        weekStarts.flatMap(lessons(forWeekStarting:))
    }

    func lessons(forWeekStarting monday: Date) -> [Lesson] {
        let calendar = SchoolCalendar.calendar
        let isCurrentWeek = SchoolCalendar.weekStart(for: reference) == monday
        var result: [Lesson] = []
        for (dayIndex, day) in Self.week.enumerated() {
            guard let date = calendar.date(byAdding: .day, value: dayIndex, to: monday) else { continue }
            let key = SchoolCalendar.dayKey(date)
            for (index, entry) in day.enumerated() {
                let bell = Self.bells[index]
                guard let start = SchoolCalendar.date(dayKey: key, time: bell.0),
                      let end = SchoolCalendar.date(dayKey: key, time: bell.1) else { continue }
                var subject = entry.0
                var teacher: String? = entry.1
                var classroom: String? = entry.2
                var status = Lesson.Status.normal
                var note: String?
                // Kilka zmian w bieżącym tygodniu, żeby było widać, jak wyglądają.
                if isCurrentWeek {
                    switch (dayIndex, index) {
                    case (1, 3):
                        status = .canceled
                    case (2, 2):
                        status = .substitution(originalSubject: "Fizyka", originalTeacher: "Piotr Zieliński")
                        subject = "Matematyka"
                        teacher = "Anna Nowak"
                        note = "Zastępstwo za nieobecnego nauczyciela"
                    case (3, 3):
                        status = .roomChange(originalClassroom: "33")
                        classroom = "Aula"
                    case (4, 1):
                        status = .substitution(originalSubject: nil, originalTeacher: "Agnieszka Mazur")
                        teacher = "Katarzyna Wójcik"
                    default:
                        break
                    }
                }
                result.append(Lesson(dayKey: key, lessonNo: index + 1, start: start, end: end, subject: subject,
                                     teacher: teacher, classroom: classroom, status: status, note: note))
            }
        }
        return result
    }

    func fetchSchoolData() async -> SchoolData {
        let calendar = SchoolCalendar.calendar
        let monday = SchoolCalendar.weekStart(for: reference)
        func day(_ offset: Int) -> String { SchoolCalendar.dayKey(calendar.date(byAdding: .day, value: offset, to: monday) ?? monday) }
        var data = SchoolData()
        data.events = [
            SchoolEvent(id: "d1", dayKey: day(2), lessonNo: 3, subject: "Fizyka", category: "sprawdzian", kind: .test,
                        content: "Dynamika — zasady Newtona", addedAt: nil),
            SchoolEvent(id: "d2", dayKey: day(3), lessonNo: 3, subject: "Matematyka", category: "kartkówka", kind: .quiz,
                        content: "Funkcja kwadratowa", addedAt: nil),
            SchoolEvent(id: "d3", dayKey: day(8), lessonNo: 2, subject: "Język angielski", category: "sprawdzian", kind: .test,
                        content: "Unit 5", addedAt: nil),
            SchoolEvent(id: "d4", dayKey: day(4), lessonNo: 2, subject: "Biologia", category: "zadanie domowe", kind: .homework,
                        content: "Notatka o fotosyntezie", addedAt: nil),
        ]
        data.notices = [
            SchoolNotice(id: "n1", subject: "Dzień otwarty szkoły", content: "Zapraszamy w sobotę od 10:00.", date: reference, wasRead: false),
        ]
        data.messages = [
            LibrusMessage(id: "m1", sender: "Anna Nowak", topic: "Wycieczka do Krakowa", preview: "Proszę o zgody do piątku.",
                          date: reference, isRead: false, hasAttachment: true),
            LibrusMessage(id: "m2", sender: "Sekretariat", topic: "Legitymacje", preview: "Do odbioru w sekretariacie.",
                          date: reference.addingTimeInterval(-86_400 * 2), isRead: true, hasAttachment: false),
        ]
        data.unreadMessages = 1
        data.fetchedAt = Date()
        return data
    }
}
