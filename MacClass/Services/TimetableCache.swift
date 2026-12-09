import Foundation

/// Ostatnio pobrany plan na dysku — aplikacja działa bez internetu.
struct TimetableCache {
    struct Snapshot: Codable, Equatable {
        var lessons: [Lesson]
        var fetchedAt: Date
        var isDemo: Bool
    }

    let fileURL: URL

    static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support")
        return base.appending(path: "MacClass", directoryHint: .isDirectory)
    }

    init(directory: URL = TimetableCache.defaultDirectory) {
        fileURL = directory.appending(path: "timetable.json")
    }

    func load() -> Snapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(Snapshot.self, from: data)
    }

    func save(_ snapshot: Snapshot) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: [.atomic])
        // Plan ucznia to dane osobowe — tylko dla właściciela konta.
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
