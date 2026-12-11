import Foundation

/// Wpis z terminarza Librusa (sprawdzian, kartkówka, zadanie domowe…).
struct SchoolEvent: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        case test, quiz, homework, other

        var title: String {
            switch self {
            case .test: String(localized: "Sprawdzian")
            case .quiz: String(localized: "Kartkówka")
            case .homework: String(localized: "Zadanie domowe")
            case .other: String(localized: "Wydarzenie")
            }
        }

        var symbol: String {
            switch self {
            case .test: "doc.text.fill"
            case .quiz: "pencil.and.list.clipboard"
            case .homework: "house.fill"
            case .other: "calendar.badge.exclamationmark"
            }
        }

        /// Sprawdziany i kartkówki — o nich przypominamy wieczorem.
        var isAssessment: Bool { self == .test || self == .quiz }

        /// Rozpoznaje rodzaj po nazwie kategorii z Librusa (szkoły nazywają je różnie).
        static func classify(_ category: String?) -> Kind {
            let name = (category ?? "").lowercased()
            if name.contains("kartk") { return .quiz }
            if ["sprawdzian", "test", "praca klasowa", "klasówka", "egzamin", "próbn"].contains(where: name.contains) { return .test }
            if name.contains("zadanie") || name.contains("domow") || name.contains("praca domowa") { return .homework }
            return .other
        }
    }

    let id: String
    let dayKey: String
    let lessonNo: Int?
    let subject: String?
    let category: String?
    let kind: Kind
    let content: String
    let addedAt: Date?

    var title: String {
        if let subject { return "\(category?.capitalizedFirst ?? kind.title) · \(subject)" }
        return category?.capitalizedFirst ?? kind.title
    }

    var date: Date? { SchoolCalendar.date(fromDayKey: dayKey) }
}

/// Ogłoszenie szkoły (tablica ogłoszeń).
struct SchoolNotice: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let subject: String
    let content: String
    let date: Date?
    let wasRead: Bool
}

/// Wiadomość ze skrzynki Librusa (wiadomosci.librus.pl).
struct LibrusMessage: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let sender: String
    let topic: String
    let preview: String
    let date: Date?
    let isRead: Bool
    let hasAttachment: Bool

    static let inboxURL = URL(string: "https://wiadomosci.librus.pl/module/inbox")!
}

enum InboxIssue: Error, Codable, Equatable, Sendable {
    case unavailable
    case session
    case connection
    case response
    case http(Int)

    var message: String {
        switch self {
        case .unavailable: String(localized: "Librus odmówił dostępu do modułu wiadomości.")
        case .session: String(localized: "Librus nie potwierdził sesji poczty. Sprawdź skrzynkę w przeglądarce.")
        case .connection: String(localized: "Nie udało się połączyć z pocztą Librusa.")
        case .response: String(localized: "Poczta Librusa zwróciła nieoczekiwany format danych.")
        case let .http(code): String(localized: "Poczta Librusa odpowiedziała kodem HTTP \(code).")
        }
    }

    init(status: Int) {
        switch status {
        case 401: self = .session
        case 403: self = .unavailable
        default: self = .http(status)
        }
    }
}

/// Terminarz, ogłoszenia i wiadomości — każda część może być niedostępna niezależnie.
struct SchoolData: Codable, Equatable, Sendable {
    var events: [SchoolEvent] = []
    var notices: [SchoolNotice] = []
    var messages: [LibrusMessage] = []
    var unreadMessages: Int?
    var eventsAvailable = true
    var messagesAvailable = true
    var inboxIssue: InboxIssue?
    var noticesAvailable: Bool?
    var fetchedAt: Date?

    func retainingUnavailableSections(from previous: SchoolData) -> SchoolData {
        var merged = self
        if !eventsAvailable { merged.events = previous.events }
        if noticesAvailable == false { merged.notices = previous.notices }
        if !messagesAvailable {
            merged.messages = previous.messages
            merged.unreadMessages = previous.unreadMessages
        }
        return merged
    }

    func events(on dayKey: String) -> [SchoolEvent] { events.filter { $0.dayKey == dayKey } }

    /// Najbliższe sprawdziany i kartkówki (od dziś).
    func upcomingAssessments(from now: Date, limit: Int = 5) -> [SchoolEvent] {
        let today = SchoolCalendar.dayKey(now)
        return events.filter { $0.kind.isAssessment && $0.dayKey >= today }
            .sorted { ($0.dayKey, $0.lessonNo ?? 0) < ($1.dayKey, $1.lessonNo ?? 0) }
            .prefix(limit).map { $0 }
    }

    /// Nadchodzące wpisy terminarza (od dziś), posortowane.
    func upcoming(from now: Date) -> [SchoolEvent] {
        let today = SchoolCalendar.dayKey(now)
        return events.filter { $0.dayKey >= today }.sorted { ($0.dayKey, $0.lessonNo ?? 0) < ($1.dayKey, $1.lessonNo ?? 0) }
    }

    /// Co nowego względem poprzedniego pobrania (do powiadomień). Pierwsze pobranie niczego nie ogłasza.
    static func newItems(previous: SchoolData?, current: SchoolData) -> (events: [SchoolEvent], notices: [SchoolNotice], messages: [LibrusMessage]) {
        guard let previous, previous.fetchedAt != nil else { return ([], [], []) }
        let oldEvents = Set(previous.events.map(\.id)), oldNotices = Set(previous.notices.map(\.id)), oldMessages = Set(previous.messages.map(\.id))
        return (
            current.events.filter { !oldEvents.contains($0.id) },
            current.notices.filter { !oldNotices.contains($0.id) && !$0.wasRead },
            current.messages.filter { !oldMessages.contains($0.id) && !$0.isRead }
        )
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// Parsowanie terminarza, ogłoszeń i wiadomości (nieoficjalne API — tolerancyjnie).
enum SchoolDataParser {
    typealias P = TimetableParser

    /// `HomeWorks/Categories` → Id → nazwa.
    static func parseCategories(_ data: Data) -> [String: String] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["Categories"] as? [[String: Any]] else { return [:] }
        var result: [String: String] = [:]
        for item in items {
            if let id = P.string(item["Id"]), let name = P.string(item["Name"]) { result[id] = name }
        }
        return result
    }

    /// `HomeWorks/` → wpisy terminarza.
    static func parseEvents(_ data: Data, categories: [String: String], subjects: [String: String]) throws -> [SchoolEvent] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw TimetableParser.ParseError.invalidJSON }
        guard let items = root["HomeWorks"] as? [[String: Any]] else { throw TimetableParser.ParseError.missingKey("HomeWorks") }
        return items.compactMap { item in
            guard let id = P.string(item["Id"]), let date = P.string(item["Date"]) else { return nil }
            let dayKey = String(date.prefix(10))
            let categoryID = (item["Category"] as? [String: Any]).flatMap { P.string($0["Id"]) }
            let category = categoryID.flatMap { categories[$0] }
            let subjectID = (item["Subject"] as? [String: Any]).flatMap { P.string($0["Id"]) }
            let subject = subjectID.flatMap { subjects[$0] }
            return SchoolEvent(
                id: id,
                dayKey: dayKey,
                lessonNo: P.int(item["LessonNo"]),
                subject: subject,
                category: category,
                kind: .classify(category),
                content: (P.string(item["Content"]) ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                addedAt: P.string(item["AddDate"]).flatMap(parseDate)
            )
        }
        .sorted { ($0.dayKey, $0.lessonNo ?? 0) < ($1.dayKey, $1.lessonNo ?? 0) }
    }

    /// `SchoolNotices` → ogłoszenia, od najnowszego.
    static func parseNotices(_ data: Data) throws -> [SchoolNotice] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw TimetableParser.ParseError.invalidJSON }
        guard let items = root["SchoolNotices"] as? [[String: Any]] else { throw TimetableParser.ParseError.missingKey("SchoolNotices") }
        return items.compactMap { item in
            guard let id = P.string(item["Id"]) else { return nil }
            return SchoolNotice(
                id: id,
                subject: P.string(item["Subject"]) ?? String(localized: "Ogłoszenie"),
                content: plainText(P.string(item["Content"]) ?? ""),
                date: (P.string(item["CreationDate"]) ?? P.string(item["StartDate"])).flatMap(parseDate),
                wasRead: P.bool(item["WasRead"])
            )
        }
        .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    /// `inbox/messages` (wiadomosci.librus.pl) → `{"data": [...]}`.
    static func parseMessages(_ data: Data) throws -> [LibrusMessage] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw TimetableParser.ParseError.invalidJSON }
        guard let items = root["data"] as? [[String: Any]] else { throw TimetableParser.ParseError.missingKey("data") }
        return items.compactMap { item in
            guard let id = P.string(item["messageId"]) else { return nil }
            let first = P.string(item["senderFirstName"]) ?? "", last = P.string(item["senderLastName"]) ?? ""
            let fullName = "\(first) \(last)".trimmingCharacters(in: .whitespaces)
            let sender = fullName.isEmpty ? (P.string(item["senderName"]) ?? "?") : fullName
            let readDate = P.string(item["readDate"])
            return LibrusMessage(
                id: id,
                sender: sender,
                topic: P.string(item["topic"]) ?? String(localized: "(bez tematu)"),
                preview: String(plainText(decodeBase64(P.string(item["content"]) ?? "")).prefix(200)),
                date: P.string(item["sendDate"]).flatMap(parseDate),
                isRead: readDate != nil && readDate?.isEmpty == false,
                hasAttachment: P.bool(item["isAnyFileAttached"])
            )
        }
    }

    /// `inbox/unreadMessagesCount` → `{"data": {"inbox": 3, …}}`.
    static func parseUnreadCount(_ data: Data) -> Int? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let counts = root["data"] as? [String: Any] else { return nil }
        return P.int(counts["inbox"])
    }

    /// Treść wiadomości bywa w base64; gdy to nie base64 — zwracamy jak jest.
    static func decodeBase64(_ text: String) -> String {
        guard let data = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let decoded = String(data: data, encoding: .utf8) else { return text }
        return decoded
    }

    /// HTML → zwykły tekst (bez znaczników, z podstawowymi encjami), białe znaki zwinięte.
    static func plainText(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "</p>", with: "\n", options: .caseInsensitive)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (entity, value) in ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&oacute;": "ó"] {
            text = text.replacingOccurrences(of: entity, with: value)
        }
        let lines = text.components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// „2026-12-10 14:05:00” albo „2026-12-10”.
    static func parseDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }
}
