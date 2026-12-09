import XCTest
@testable import MacClass

final class UpdateCheckerTests: XCTestCase {
    func testVersionComparison() {
        XCTAssertTrue(VersionComparator.isNewer("v1.1.0", than: "1.0.0"))
        XCTAssertTrue(VersionComparator.isNewer("1.10.0", than: "1.9.9"))
        XCTAssertTrue(VersionComparator.isNewer("2", than: "1.99"))
        XCTAssertFalse(VersionComparator.isNewer("v1.1.0", than: "1.1.0"))
        XCTAssertFalse(VersionComparator.isNewer("1.1", than: "1.1.0"))
        XCTAssertFalse(VersionComparator.isNewer("1.0.9", than: "1.1.0"))
        XCTAssertEqual(VersionComparator.components("v1.2.3-beta"), [1, 2, 3])
    }

    func testParsesGitHubReleaseJSON() throws {
        let json = #"{"tag_name":"v1.2.0","html_url":"https://github.com/gaddlyfr/App/releases/tag/v1.2.0","published_at":"2026-12-09T12:00:00Z","draft":false}"#
        let release = try GitHubReleaseFetcher.parse(Data(json.utf8))
        XCTAssertEqual(release.version, "v1.2.0")
        XCTAssertEqual(release.url.absoluteString, "https://github.com/gaddlyfr/App/releases/tag/v1.2.0")
        XCTAssertNotNil(release.publishedAt)
        XCTAssertThrowsError(try GitHubReleaseFetcher.parse(Data(#"{"message":"Not Found"}"#.utf8)))
    }

    @MainActor
    func testCheckerReportsUpdateAndRemembersSetting() async throws {
        struct Fake: ReleaseFetching {
            let version: String
            func latestRelease(repository: String) async throws -> AppRelease {
                AppRelease(version: version, url: URL(string: "https://github.com/gaddlyfr/\(repository)/releases/latest")!, publishedAt: nil)
            }
        }
        let suite = "UpdateTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let newer = UpdateChecker(repository: "App", currentVersion: "1.1.0", fetcher: Fake(version: "v1.2.0"), defaults: defaults)
        XCTAssertFalse(newer.updateAvailable)
        await newer.checkNow()
        XCTAssertTrue(newer.updateAvailable)
        XCTAssertEqual(newer.latestVersionText, "1.2.0")
        XCTAssertNotNil(defaults.object(forKey: "lastUpdateCheck"))

        let same = UpdateChecker(repository: "App", currentVersion: "1.2.0", fetcher: Fake(version: "v1.2.0"), defaults: defaults)
        await same.checkNow()
        XCTAssertFalse(same.updateAvailable)

        same.automaticChecks = false
        XCTAssertFalse(UpdateChecker(repository: "App", fetcher: Fake(version: "1"), defaults: defaults).automaticChecks)
    }
}
