import AppKit
import Observation

/// Najnowsze wydanie aplikacji na GitHubie.
struct AppRelease: Equatable, Sendable {
    let version: String
    let url: URL
    let publishedAt: Date?
    /// Paczka .zip z aplikacją (z załączników wydania) — do instalacji jednym kliknięciem.
    var downloadURL: URL? = nil
}

/// Porównywanie numerów wersji („v1.10.0” > „1.9.2”).
enum VersionComparator {
    static func components(_ version: String) -> [Int] {
        var text = version.trimmingCharacters(in: .whitespaces)
        if text.first == "v" || text.first == "V" { text.removeFirst() }
        return text.split(separator: ".").map { part in Int(part.prefix { $0.isNumber }) ?? 0 }
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = components(candidate), b = components(current)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }
}

protocol ReleaseFetching: Sendable {
    func latestRelease(repository: String) async throws -> AppRelease
}

/// Publiczne API GitHuba (bez logowania). Wysyłany jest tylko adres repozytorium — żadnych danych o Tobie.
struct GitHubReleaseFetcher: ReleaseFetching {
    static let owner = "gaddlyfr"

    func latestRelease(repository: String) async throws -> AppRelease {
        guard let url = URL(string: "https://api.github.com/repos/\(Self.owner)/\(repository)/releases/latest") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("\(repository)-UpdateCheck", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw URLError(.badServerResponse)
        }
        return try Self.parse(data)
    }

    static func parse(_ data: Data) throws -> AppRelease {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:)) else {
            throw URLError(.cannotParseResponse)
        }
        let published = (json["published_at"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
        let zip = (json["assets"] as? [[String: Any]] ?? [])
            .first { ($0["name"] as? String)?.lowercased().hasSuffix(".zip") == true }
            .flatMap { ($0["browser_download_url"] as? String).flatMap(URL.init(string:)) }
            .flatMap { UpdateInstaller.isTrustedDownload($0) ? $0 : nil }
        return AppRelease(version: tag, url: page, publishedAt: published, downloadURL: zip)
    }
}

/// Sprawdza, czy na GitHubie jest nowsza wersja aplikacji. Nic nie pobiera ani nie instaluje samo.
@Observable
@MainActor
final class UpdateChecker {
    let repository: String
    let currentVersion: String
    private(set) var latest: AppRelease?
    private(set) var isChecking = false
    private(set) var lastChecked: Date?
    private(set) var lastError: String?
    private(set) var installState: UpdateInstaller.State = .idle

    var automaticChecks: Bool {
        didSet {
            defaults.set(automaticChecks, forKey: "checkForUpdates")
            if automaticChecks { startAutomaticChecks() } else { stopAutomaticChecks() }
        }
    }

    @ObservationIgnored private let fetcher: ReleaseFetching
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var timer: Timer?

    static let interval: TimeInterval = 24 * 3600

    init(
        repository: String,
        currentVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0",
        fetcher: ReleaseFetching = GitHubReleaseFetcher(),
        defaults: UserDefaults = .standard
    ) {
        self.repository = repository
        self.currentVersion = currentVersion
        self.fetcher = fetcher
        self.defaults = defaults
        automaticChecks = defaults.object(forKey: "checkForUpdates") as? Bool ?? true
        lastChecked = defaults.object(forKey: "lastUpdateCheck") as? Date
    }

    var updateAvailable: Bool {
        latest.map { VersionComparator.isNewer($0.version, than: currentVersion) } ?? false
    }

    var latestVersionText: String {
        latest.map { $0.version.hasPrefix("v") ? String($0.version.dropFirst()) : $0.version } ?? ""
    }

    /// Sprawdzenie przy starcie (jeśli minęła doba) i potem raz dziennie.
    func startAutomaticChecks() {
        guard automaticChecks, timer == nil else { return }
        if lastChecked.map({ Date().timeIntervalSince($0) > Self.interval }) ?? true {
            Task { await checkNow() }
        }
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = Task { await self?.checkNow() } }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stopAutomaticChecks() {
        timer?.invalidate()
        timer = nil
    }

    func checkNow() async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        do {
            latest = try await fetcher.latestRelease(repository: repository)
            lastError = nil
        } catch {
            lastError = String(localized: "Nie udało się sprawdzić aktualizacji.")
        }
        lastChecked = Date()
        defaults.set(lastChecked, forKey: "lastUpdateCheck")
    }

    var canInstall: Bool { updateAvailable && latest?.downloadURL != nil }

    /// Pobiera, sprawdza i instaluje nową wersję, a potem uruchamia aplikację ponownie.
    func installUpdate() async {
        guard let release = latest, let zip = release.downloadURL, installState.isIdleOrFailed else { return }
        installState = .downloading
        do {
            let target = Bundle.main.bundleURL
            let installed = try await UpdateInstaller.install(
                from: zip,
                expectedVersion: release.version,
                bundleID: Bundle.main.bundleIdentifier ?? "",
                target: target
            ) { [weak self] state in
                Task { @MainActor in self?.installState = state }
            }
            installState = .relaunching
            UpdateInstaller.relaunch(installed)
        } catch {
            installState = .failed(error.localizedDescription)
        }
    }

    func openReleasePage() {
        guard let url = latest?.url else { return }
        NSWorkspace.shared.open(url)
    }
}
