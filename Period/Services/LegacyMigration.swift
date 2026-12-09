import Foundation

/// Jednorazowe przeniesienie danych z poprzednich nazw aplikacji:
/// „MacClass” (com.local.macclass, do 1.2.1) i „Dzwonek” (com.local.dzwonek, do 1.0.0).
enum LegacyMigration {
    struct PreviousApp {
        let bundleID: String
        let keychainService: String
        let directoryName: String
        let flagKey: String
    }

    /// Poprzednie wersje — od najnowszej (jej dane mają pierwszeństwo).
    static let previousApps = [
        PreviousApp(bundleID: "com.local.macclass", keychainService: "com.local.macclass.librus",
                    directoryName: "MacClass", flagKey: "migratedFromMacClass"),
        PreviousApp(bundleID: "com.local.dzwonek", keychainService: "com.local.dzwonek.librus",
                    directoryName: "Dzwonek", flagKey: "migratedFromDzwonek"),
    ]
    static let oldBundleID = "com.local.dzwonek"
    static let oldKeychainService = "com.local.dzwonek.librus"
    static let defaultsKeys = ["notifyChanges", "reminderMinutes", "showCountdown", "showCountdowns", "rememberPassword",
                               "lastLogin", "demoMode", "winterBreakStart", "checkForUpdates", "popoverTab"]

    /// Kopiuje wybrane klucze ze starej domeny UserDefaults (tylko te, których nie ma w nowej). Uruchamia się raz.
    @discardableResult
    static func migrateDefaults(from old: UserDefaults?, to new: UserDefaults, keys: [String], flag: String) -> Int {
        guard !new.bool(forKey: flag) else { return 0 }
        defer { new.set(true, forKey: flag) }
        guard let old else { return 0 }
        var copied = 0
        for key in keys where new.object(forKey: key) == nil {
            if let value = old.object(forKey: key) {
                new.set(value, forKey: key)
                copied += 1
            }
        }
        return copied
    }

    /// Przenosi zapisane logowanie do nowego wpisu Pęku kluczy i usuwa stary.
    @discardableResult
    static func migrateKeychain(from old: KeychainStore, to new: KeychainStore) -> Bool {
        guard new.storedLogin() == nil, old.storedLogin() != nil, let credentials = old.load() else { return false }
        do {
            try new.save(credentials)
            old.delete()
            return true
        } catch {
            return false
        }
    }

    /// Przenosi katalog z danymi (np. pobrany plan), jeśli nowego jeszcze nie ma.
    @discardableResult
    static func migrateDirectory(from old: URL, to new: URL) -> Bool {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: old.path), !fileManager.fileExists(atPath: new.path) else { return false }
        try? fileManager.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? fileManager.moveItem(at: old, to: new)) != nil
    }

    /// Wszystkie migracje dla prawdziwej aplikacji (nie w testach).
    static func runAll() {
        let support = TimetableCache.defaultDirectory
        for app in previousApps {
            migrateDefaults(from: UserDefaults(suiteName: app.bundleID), to: .standard, keys: defaultsKeys, flag: app.flagKey)
            migrateDirectory(from: support.deletingLastPathComponent().appending(path: app.directoryName), to: support)
        }
        // Na końcu: odczyt starego hasła może wymagać zgody w oknie Pęku kluczy (bierzemy pierwsze znalezione).
        for app in previousApps where migrateKeychain(from: KeychainStore(service: app.keychainService), to: KeychainStore()) {
            break
        }
    }
}
