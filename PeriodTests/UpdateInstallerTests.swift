import XCTest
@testable import Period

final class UpdateInstallerTests: XCTestCase {
    private var work: URL!

    override func setUpWithError() throws {
        work = FileManager.default.temporaryDirectory.appending(path: "UpdateInstallerTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: work)
    }

    /// Minimalna aplikacja podpisana ad hoc, spakowana jak w wydaniach (ditto --keepParent).
    private func makeZip(bundleID: String, version: String) throws -> URL {
        let folder = work.appending(path: "build-\(UUID().uuidString)")
        let app = folder.appending(path: "Test.app")
        let macOS = app.appending(path: "Contents/MacOS")
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleIdentifier": bundleID, "CFBundleShortVersionString": version,
                                    "CFBundleExecutable": "Test", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: app.appending(path: "Contents/Info.plist"))
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: macOS.appending(path: "Test"))
        try UpdateInstaller.run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        let zip = folder.appending(path: "Test.zip")
        try UpdateInstaller.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", app.path, zip.path])
        return zip
    }

    func testReplacingWithoutTrashCleansUpStaging() throws {
        let target = work.appending(path: "Test.app")
        let source = work.appending(path: "New.app")
        try Data("old".utf8).write(to: target)
        try Data("new".utf8).write(to: source)
        _ = try UpdateInstaller.replace(target: target, with: source, moveOldToTrash: false)
        XCTAssertEqual(try Data(contentsOf: target), Data("new".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: work.path), ["Test.app"])
    }

    func testFailedStagingPreservesInstalledApp() throws {
        let target = work.appending(path: "Test.app")
        try Data("old".utf8).write(to: target)
        XCTAssertThrowsError(try UpdateInstaller.replace(target: target, with: work.appending(path: "Missing.app"),
                                                          moveOldToTrash: false))
        XCTAssertEqual(try Data(contentsOf: target), Data("old".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: work.path), ["Test.app"])
    }

    func testInstallKeepsWritableBundleLocation() {
        let bundle = work.appending(path: "Test.app")
        XCTAssertEqual(UpdateInstaller.installTarget(for: bundle), bundle)
    }

    func testOffersMoveForDownloadsAndReadOnlyVolumes() {
        let downloads = work.appending(path: "Downloads")
        let installed = work.appending(path: "Applications/Test.app")
        let diskImage = work.appending(path: "Volumes/Test/Test.app")
        let translocated = work.appending(path: "AppTranslocation/id/d/Test.app")
        XCTAssertTrue(MoveToApplications.needsMove(downloads.appending(path: "Test.app"), downloads: downloads, readOnly: false))
        XCTAssertTrue(MoveToApplications.needsMove(diskImage, downloads: downloads, readOnly: true))
        XCTAssertTrue(MoveToApplications.needsMove(translocated, downloads: downloads, readOnly: false))
        XCTAssertFalse(MoveToApplications.needsMove(installed, downloads: downloads, readOnly: false))
    }

    func testInstallReplacesOldVersion() async throws {
        let old = try makeZip(bundleID: "com.local.test", version: "1.0.0")
        let target = work.appending(path: "Applications/Test.app")
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try UpdateInstaller.run("/usr/bin/ditto", ["-x", "-k", old.path, target.deletingLastPathComponent().path])
        let new = try makeZip(bundleID: "com.local.test", version: "1.1.0")

        let installed = try await UpdateInstaller.install(from: new, expectedVersion: "v1.1.0", bundleID: "com.local.test",
                                                          target: target, moveOldToTrash: false)
        XCTAssertEqual(Bundle(url: installed)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, "1.1.0")
    }

    func testRejectsWrongBundleAndVersion() async throws {
        let target = work.appending(path: "Test.app")
        let other = try makeZip(bundleID: "com.evil.app", version: "1.1.0")
        do {
            _ = try await UpdateInstaller.install(from: other, expectedVersion: "1.1.0", bundleID: "com.local.test", target: target, moveOldToTrash: false)
            XCTFail("Powinno odrzucić inną aplikację")
        } catch let error as UpdateInstaller.InstallError {
            XCTAssertEqual(error, .wrongBundle("com.evil.app"))
        }
        let older = try makeZip(bundleID: "com.local.test", version: "1.0.0")
        do {
            _ = try await UpdateInstaller.install(from: older, expectedVersion: "1.1.0", bundleID: "com.local.test", target: target, moveOldToTrash: false)
            XCTFail("Powinno odrzucić inną wersję")
        } catch let error as UpdateInstaller.InstallError {
            XCTAssertEqual(error, .wrongVersion("1.0.0"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }

    func testReleaseZipAssetOnlyFromGitHub() throws {
        let json = #"{"tag_name":"v2.0.0","html_url":"https://github.com/gaddlyfr/App/releases/tag/v2.0.0","assets":[{"name":"App-2.0.0.zip","browser_download_url":"https://github.com/gaddlyfr/App/releases/download/v2.0.0/App-2.0.0.zip"}]}"#
        XCTAssertEqual(try GitHubReleaseFetcher.parse(Data(json.utf8)).downloadURL?.lastPathComponent, "App-2.0.0.zip")
        let evil = #"{"tag_name":"v2.0.0","html_url":"https://github.com/x","assets":[{"name":"a.zip","browser_download_url":"https://evil.example/a.zip"}]}"#
        XCTAssertNil(try GitHubReleaseFetcher.parse(Data(evil.utf8)).downloadURL)
        XCTAssertFalse(UpdateInstaller.isTrustedDownload(URL(string: "http://github.com/a.zip")!))
        XCTAssertTrue(UpdateInstaller.isTrustedDownload(URL(string: "https://objects.githubusercontent.com/a")!))
    }
}

@MainActor
final class AutoUpdateTests: XCTestCase {
    struct Fake: ReleaseFetching {
        var zip: URL? = URL(string: "https://github.com/gaddlyfr/App/releases/download/v2.0.0/App-2.0.0.zip")
        func latestRelease(repository: String) async throws -> AppRelease {
            AppRelease(version: "v2.0.0", url: URL(string: "https://github.com/gaddlyfr/App")!, publishedAt: nil, downloadURL: zip)
        }
    }

    private func defaults() -> UserDefaults {
        let suite = "AutoUpdateTests-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }

    func testAutoInstallDecision() async {
        let d = defaults()
        let checker = UpdateChecker(repository: "App", currentVersion: "1.0.0", fetcher: Fake(), defaults: d)
        XCTAssertTrue(checker.automaticInstall, "Domyślnie aktualizacje instalują się same")
        XCTAssertFalse(checker.shouldAutoInstall(), "Bez sprawdzenia nie ma czego instalować")
        await checker.checkNow()
        XCTAssertTrue(checker.shouldAutoInstall())
        checker.automaticInstall = false
        XCTAssertFalse(checker.shouldAutoInstall())
        checker.automaticInstall = true
        // Po nieudanej próbie tej samej wersji — przerwa na dobę.
        d.set("v2.0.0", forKey: "failedUpdateVersion")
        d.set(Date(), forKey: "failedUpdateAt")
        XCTAssertFalse(checker.shouldAutoInstall())
        XCTAssertTrue(checker.shouldAutoInstall(now: Date().addingTimeInterval(90_000)))
    }

    func testNoAutoInstallWithoutPackage() async {
        let checker = UpdateChecker(repository: "App", currentVersion: "1.0.0", fetcher: Fake(zip: nil), defaults: defaults())
        await checker.checkNow()
        XCTAssertTrue(checker.updateAvailable)
        XCTAssertFalse(checker.shouldAutoInstall())
    }

    func testJustUpdatedBanner() {
        let d = defaults()
        _ = UpdateChecker(repository: "App", currentVersion: "1.0.0", fetcher: Fake(), defaults: d)
        let first = UpdateChecker(repository: "App", currentVersion: "1.0.0", fetcher: Fake(), defaults: d)
        XCTAssertNil(first.justUpdatedTo)
        let updated = UpdateChecker(repository: "App", currentVersion: "1.1.0", fetcher: Fake(), defaults: d)
        XCTAssertEqual(updated.justUpdatedTo, "1.1.0")
        updated.dismissJustUpdated()
        XCTAssertNil(UpdateChecker(repository: "App", currentVersion: "1.1.0", fetcher: Fake(), defaults: d).justUpdatedTo)
        // Pierwsze uruchomienie w ogóle — bez banera.
        XCTAssertNil(UpdateChecker(repository: "App", currentVersion: "1.1.0", fetcher: Fake(), defaults: defaults()).justUpdatedTo)
    }
}
