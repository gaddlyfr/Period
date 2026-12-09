import XCTest
@testable import Period

final class LegacyMigrationTests: XCTestCase {
    func testDefaultsAreCopiedOnceWithoutOverwriting() throws {
        let oldSuite = "PeriodOld-\(UUID().uuidString)", newSuite = "PeriodNew-\(UUID().uuidString)"
        let old = try XCTUnwrap(UserDefaults(suiteName: oldSuite)), new = try XCTUnwrap(UserDefaults(suiteName: newSuite))
        defer { old.removePersistentDomain(forName: oldSuite); new.removePersistentDomain(forName: newSuite) }
        old.set(5, forKey: "reminderMinutes")
        old.set("1234567u", forKey: "lastLogin")
        old.set(false, forKey: "showCountdown")
        new.set(true, forKey: "showCountdown") // nowsze ustawienie ma pierwszeństwo

        let copied = LegacyMigration.migrateDefaults(from: old, to: new, keys: LegacyMigration.defaultsKeys, flag: "flag")
        XCTAssertEqual(copied, 2)
        XCTAssertEqual(new.integer(forKey: "reminderMinutes"), 5)
        XCTAssertEqual(new.string(forKey: "lastLogin"), "1234567u")
        XCTAssertTrue(new.bool(forKey: "showCountdown"))

        old.set(10, forKey: "notifyChanges")
        XCTAssertEqual(LegacyMigration.migrateDefaults(from: old, to: new, keys: LegacyMigration.defaultsKeys, flag: "flag"), 0, "Tylko raz")
    }

    func testKeychainLoginMovesToNewServiceAndOldIsRemoved() throws {
        let old = KeychainStore(service: "com.local.tests.old.\(UUID().uuidString)")
        let new = KeychainStore(service: "com.local.tests.new.\(UUID().uuidString)")
        defer { old.delete(); new.delete() }
        try old.save(LibrusCredentials(login: "1234567u", password: "hasło"))

        XCTAssertTrue(LegacyMigration.migrateKeychain(from: old, to: new))
        XCTAssertEqual(new.load(), LibrusCredentials(login: "1234567u", password: "hasło"))
        XCTAssertNil(old.storedLogin(), "Stary wpis usunięty")
        XCTAssertFalse(LegacyMigration.migrateKeychain(from: old, to: new), "Nic więcej do przeniesienia")
    }

    func testDirectoryMovedOnlyWhenNewMissing() throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "PeriodMigration-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let old = base.appending(path: "Dzwonek"), new = base.appending(path: "Period")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("plan".utf8).write(to: old.appending(path: "timetable.json"))

        XCTAssertTrue(LegacyMigration.migrateDirectory(from: old, to: new))
        XCTAssertEqual(try String(contentsOf: new.appending(path: "timetable.json"), encoding: .utf8), "plan")
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertFalse(LegacyMigration.migrateDirectory(from: old, to: new))
    }

    func testOldIdentifiersPointToDzwonek() {
        XCTAssertEqual(LegacyMigration.oldBundleID, "com.local.dzwonek")
        XCTAssertEqual(LegacyMigration.oldKeychainService, "com.local.dzwonek.librus")
        XCTAssertEqual(KeychainStore().service, "com.local.period.librus")
    }

    func testPreviousNamesNewestFirst() {
        XCTAssertEqual(LegacyMigration.previousApps.map(\.bundleID), ["com.local.macclass", "com.local.dzwonek"])
        XCTAssertEqual(LegacyMigration.previousApps.map(\.keychainService), ["com.local.macclass.librus", "com.local.dzwonek.librus"])
        XCTAssertEqual(LegacyMigration.previousApps.map(\.directoryName), ["MacClass", "Dzwonek"])
        XCTAssertEqual(Bundle.main.bundleIdentifier, "com.local.period")
    }
}
