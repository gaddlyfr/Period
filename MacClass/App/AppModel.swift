import AppKit
import Observation
import ServiceManagement

@Observable
@MainActor
final class AppModel {
    enum Mode: Equatable {
        case needsLogin
        case demo
        case librus(login: String)
    }

    private(set) var mode: Mode = .needsLogin
    private(set) var lessons: [Lesson] = []
    private(set) var lastUpdated: Date?
    private(set) var isRefreshing = false
    private(set) var isLoggingIn = false
    var errorMessage: String?
    /// Szczegóły ostatniego nieudanego logowania (bez haseł) — do skopiowania przy zgłaszaniu problemu.
    private(set) var lastDiagnostics: String?
    /// Zegar odświeżany co 15 s — od niego zależy pasek menu.
    private(set) var now = Date()
    var selectedDayKey = SchoolCalendar.dayKey(Date())

    // Ustawienia
    var notifyChanges: Bool { didSet { defaults.set(notifyChanges, forKey: "notifyChanges") } }
    var reminderMinutes: Int { didSet { defaults.set(reminderMinutes, forKey: "reminderMinutes"); Task { await scheduleReminders() } } }
    var showCountdown: Bool { didSet { defaults.set(showCountdown, forKey: "showCountdown") } }
    /// Karta „Odliczanie” (weekend, święta, ferie, wakacje) w okienku.
    var showCountdowns: Bool { didSet { defaults.set(showCountdowns, forKey: "showCountdowns") } }
    /// Początek ferii zimowych (różny w województwach) — ustawiany ręcznie.
    var winterBreakStart: Date? { didSet { defaults.set(winterBreakStart, forKey: "winterBreakStart") } }
    /// Zapamiętaj hasło w Pęku kluczy i loguj automatycznie po każdym uruchomieniu.
    private(set) var rememberPassword: Bool
    /// Ostatnio używany login (bez hasła) — podpowiedź w formularzu.
    private(set) var savedLogin: String?
    var launchAtLogin = SMAppService.mainApp.status == .enabled
    let updates = UpdateChecker(repository: "MacClass")

    @ObservationIgnored private let keychain: KeychainStore
    @ObservationIgnored private let sessionCredentials = CredentialsBox()
    @ObservationIgnored private let cache: TimetableCache
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let notifier = Notifier()
    @ObservationIgnored private var librus: LibrusClient?
    @ObservationIgnored private var clockTimer: Timer?
    @ObservationIgnored private var refreshTimer: Timer?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?

    static let refreshInterval: TimeInterval = 30 * 60

    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    init(keychain: KeychainStore = KeychainStore(), cache: TimetableCache = TimetableCache(), defaults: UserDefaults = .standard) {
        // Dane sprzed zmiany nazwy aplikacji — tylko w prawdziwej aplikacji, przed odczytem ustawień.
        if defaults === UserDefaults.standard && !Self.isRunningTests { LegacyMigration.runAll() }
        self.keychain = keychain
        self.cache = cache
        self.defaults = defaults
        notifyChanges = defaults.object(forKey: "notifyChanges") as? Bool ?? true
        reminderMinutes = defaults.object(forKey: "reminderMinutes") as? Int ?? 0
        showCountdown = defaults.object(forKey: "showCountdown") as? Bool ?? true
        showCountdowns = defaults.object(forKey: "showCountdowns") as? Bool ?? true
        winterBreakStart = defaults.object(forKey: "winterBreakStart") as? Date

        if let snapshot = cache.load() {
            lessons = snapshot.lessons
            lastUpdated = snapshot.fetchedAt
        }
        rememberPassword = defaults.object(forKey: "rememberPassword") as? Bool ?? true
        savedLogin = keychain.storedLogin() ?? defaults.string(forKey: "lastLogin")
        // Hasło czytamy dopiero przy logowaniu — tu wystarczy wiedzieć, że jest zapisane.
        if let login = keychain.storedLogin() {
            mode = .librus(login: login)
            librus = makeClient()
        } else if defaults.bool(forKey: "demoMode") {
            mode = .demo
        }
        guard !Self.isRunningTests else { return }
        updates.startAutomaticChecks()
        startTimers()
        Task { await refresh() }
    }

    // MARK: Wyliczenia

    var status: NowStatus { ScheduleEngine.status(at: now, lessons: lessons) }

    var menuTitle: String {
        guard showCountdown else { return "" }
        return ScheduleEngine.menuTitle(for: status, now: now)
    }

    /// Dni robocze bieżącego i następnego tygodnia, dla których jest plan.
    var availableDays: [String] {
        Array(Set(lessons.map(\.dayKey))).sorted()
    }

    var countdowns: [Countdown] {
        Countdowns.all(lessons: lessons, now: now, winterBreakStart: winterBreakStart)
    }

    func lessons(on dayKey: String) -> [Lesson] {
        ScheduleEngine.lessons(on: dayKey, from: lessons)
    }

    func hasChanges(on dayKey: String) -> Bool {
        lessons.contains { $0.dayKey == dayKey && $0.hasChange }
    }

    /// Dzień pokazywany domyślnie: dziś, a po lekcjach — następny dzień z planem.
    func defaultDayKey() -> String {
        let today = SchoolCalendar.dayKey(now)
        if case let .dayOver(next) = status, let next { return next.dayKey }
        if availableDays.contains(today) { return today }
        return availableDays.first { $0 > today } ?? today
    }

    // MARK: Konto

    func login(_ login: String, password: String) async {
        let credentials = LibrusCredentials(login: login.trimmingCharacters(in: .whitespaces), password: password)
        guard !credentials.login.isEmpty, !credentials.password.isEmpty else {
            errorMessage = String(localized: "Wpisz login i hasło.")
            return
        }
        isLoggingIn = true
        errorMessage = nil
        defer { isLoggingIn = false }

        let client = LibrusClient(credentials: { credentials })
        lastDiagnostics = nil
        do {
            try await client.login()
            sessionCredentials.value = credentials
            if rememberPassword {
                try keychain.save(credentials)
            } else {
                keychain.delete()
            }
            savedLogin = credentials.login
            defaults.set(credentials.login, forKey: "lastLogin")
            defaults.set(false, forKey: "demoMode")
            librus = makeClient()
            mode = .librus(login: credentials.login)
            lessons = []
            if notifyChanges || reminderMinutes > 0 { _ = await notifier.requestAuthorization() }
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
            await recordDiagnostics(from: client, error: error)
        }
    }

    /// Zapisuje ślad logowania (bez haseł i wartości ciasteczek) w pamięci i w ~/Library/Logs/MacClass/login.log.
    private func recordDiagnostics(from client: LibrusClient, error: Error) async {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let report = [
            "MacClass \(version), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Błąd: \(error.localizedDescription)",
            await client.diagnostics(),
        ].joined(separator: "\n")
        lastDiagnostics = report
        let logs = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/MacClass")
        try? FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        try? (report + "\n").write(to: logs.appending(path: "login.log"), atomically: true, encoding: .utf8)
    }

    func copyDiagnostics() {
        guard let lastDiagnostics else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lastDiagnostics, forType: .string)
    }

    func enableDemo() {
        defaults.set(true, forKey: "demoMode")
        mode = .demo
        lessons = []
        errorMessage = nil
        Task { await refresh() }
    }

    func logout() {
        let client = librus
        Task { await client?.logout() }
        keychain.delete()
        sessionCredentials.value = nil
        savedLogin = nil
        defaults.removeObject(forKey: "lastLogin")
        cache.clear()
        if !Self.isRunningTests { notifier.removeAll() }
        defaults.set(false, forKey: "demoMode")
        librus = nil
        lessons = []
        lastUpdated = nil
        errorMessage = nil
        lastDiagnostics = nil
        mode = .needsLogin
    }

    // MARK: Odświeżanie

    func refresh() async {
        guard !isRefreshing, mode != .needsLogin else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let monday = SchoolCalendar.weekStart(for: Date())
        let nextMonday = SchoolCalendar.calendar.date(byAdding: .day, value: 7, to: monday) ?? monday
        let provider: TimetableProviding = mode == .demo ? DemoTimetable() : (librus ?? makeClient())
        do {
            let fetched = try await provider.fetchLessons(weekStarts: [monday, nextMonday])
            let changes = ChangeDetector.newChanges(previous: lessons, current: fetched, now: Date())
            lessons = fetched
            lastUpdated = Date()
            errorMessage = nil
            cache.save(.init(lessons: fetched, fetchedAt: Date(), isDemo: mode == .demo))
            if notifyChanges, mode != .demo, !changes.isEmpty {
                notifier.announce(changes: changes)
            }
            await scheduleReminders()
            if !availableDays.contains(selectedDayKey) { selectedDayKey = defaultDayKey() }
        } catch {
            // Zostawiamy ostatni plan z pamięci podręcznej i pokazujemy błąd.
            errorMessage = error.localizedDescription
            if let client = librus, case LibrusError.loginFailed = error {
                await recordDiagnostics(from: client, error: error)
            }
            // Pęk kluczy nie wydał hasła (np. po aktualizacji aplikacji kliknięto „Odmów”) — prosimy o nie ponownie.
            if case LibrusError.missingCredentials = error, mode != .demo {
                mode = .needsLogin
                errorMessage = String(localized: "Pęk kluczy nie udostępnił zapisanego hasła. Wpisz je ponownie — jeśli macOS zapyta o dostęp, kliknij „Zawsze pozwalaj”.")
            }
        }
    }

    private func scheduleReminders() async {
        guard !Self.isRunningTests else { return }
        if reminderMinutes > 0 { _ = await notifier.requestAuthorization() }
        await notifier.scheduleReminders(for: lessons, minutesBefore: reminderMinutes)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            errorMessage = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setNotifyChanges(_ enabled: Bool) {
        notifyChanges = enabled
        if enabled { Task { _ = await notifier.requestAuthorization() } }
    }

    // MARK: Prywatne

    private func makeClient() -> LibrusClient {
        let keychain = keychain
        let box = sessionCredentials
        return LibrusClient(credentials: {
            // Najpierw pamięć (bez ponownych pytań Pęku kluczy), potem Pęk kluczy.
            if let cached = box.value { return cached }
            let loaded = keychain.load()
            box.value = loaded
            return loaded
        })
    }

    /// Wyłączenie usuwa hasło z Pęku kluczy (sesja trwa do zamknięcia aplikacji); włączenie zapisuje bieżące.
    func setRememberPassword(_ enabled: Bool) {
        rememberPassword = enabled
        defaults.set(enabled, forKey: "rememberPassword")
        if enabled {
            if let credentials = sessionCredentials.value { try? keychain.save(credentials) }
        } else {
            if sessionCredentials.value == nil { sessionCredentials.value = keychain.load() }
            keychain.delete()
        }
    }

    var isPasswordStored: Bool { keychain.storedLogin() != nil }

    private func startTimers() {
        let clock = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.now = Date() }
        }
        RunLoop.main.add(clock, forMode: .common)
        clockTimer = clock

        let refresh = Timer(timeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = Task { await self?.refresh() } }
        }
        RunLoop.main.add(refresh, forMode: .common)
        refreshTimer = refresh

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.now = Date()
                Task { await self?.refresh() }
            }
        }
    }
}
