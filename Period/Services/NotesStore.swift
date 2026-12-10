import Foundation

/// Notatka przypięta do przedmiotu, np. „przynieść cyrkiel”.
/// `dayKey == nil` — przy każdej lekcji przedmiotu; z datą — tylko na tę jedną lekcję (potem znika).
struct LessonNote: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    let subject: String
    var text: String
    var dayKey: String?
    var createdAt = Date()

    var isOneTime: Bool { dayKey != nil }

    func applies(to lesson: Lesson) -> Bool {
        lesson.subject.caseInsensitiveCompare(subject) == .orderedSame && (dayKey == nil || dayKey == lesson.dayKey)
    }
}

/// Notatki w ~/Library/Application Support/Period/notes.json (prawa 600).
struct NotesStore {
    let fileURL: URL

    init(directory: URL = TimetableCache.defaultDirectory) {
        fileURL = directory.appending(path: "notes.json")
    }

    func load() -> [LessonNote] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([LessonNote].self, from: data)) ?? []
    }

    func save(_ notes: [LessonNote]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(notes) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    /// Usuwa jednorazowe notatki z minionych dni.
    static func pruned(_ notes: [LessonNote], today: String) -> [LessonNote] {
        notes.filter { note in note.dayKey.map { $0 >= today } ?? true }
    }
}

/// Terminarz, ogłoszenia i wiadomości z ostatniego pobrania (school.json, prawa 600).
struct SchoolDataCache {
    let fileURL: URL

    init(directory: URL = TimetableCache.defaultDirectory) {
        fileURL = directory.appending(path: "school.json")
    }

    func load() -> SchoolData? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SchoolData.self, from: data)
    }

    func save(_ value: SchoolData) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
