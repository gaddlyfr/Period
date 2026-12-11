import Foundation
import OSLog

struct LibrusCredentials: Equatable, Sendable {
    let login: String
    let password: String
}

enum LibrusError: LocalizedError, Equatable {
    case missingCredentials
    case invalidCredentials
    case captchaRequired
    case loginFailed(String)
    case timetableNotPublished
    case moduleNotAvailable
    case unexpectedStatus(Int)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .missingCredentials: String(localized: "Zaloguj się do Librusa.")
        case .invalidCredentials: String(localized: "Librus odrzucił login lub hasło.")
        case .captchaRequired: String(localized: "Librus prosi o weryfikację captcha. Zaloguj się raz w przeglądarce na synergia.librus.pl i spróbuj ponownie.")
        case let .loginFailed(detail): String(localized: "Nie udało się zalogować do Librusa (\(detail)).")
        case .timetableNotPublished: String(localized: "Szkoła nie opublikowała jeszcze planu na ten tydzień.")
        case .moduleNotAvailable: String(localized: "Plan lekcji nie jest dostępny dla tego konta.")
        case let .unexpectedStatus(code): String(localized: "Librus odpowiedział nieoczekiwanie (HTTP \(code)).")
        case let .network(message): String(localized: "Brak połączenia z Librusem: \(message)")
        }
    }
}

protocol TimetableProviding: Sendable {
    /// Lekcje z podanych tygodni (daty = poniedziałki).
    func fetchLessons(weekStarts: [Date]) async throws -> [Lesson]
    /// Terminarz, ogłoszenia i wiadomości. Błędy poszczególnych części nie przerywają pobierania.
    func fetchSchoolData() async -> SchoolData
}

/// Odpowiedź na wysłanie formularza logowania: `{"status":"ok","goTo":"/OAuth/Authorization/2FA?client_id=46"}`.
enum LoginResponse: Equatable {
    case accepted(goTo: String)
    case rejected(message: String?)

    static func parse(_ data: Data) -> LoginResponse {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .rejected(message: nil)
        }
        let status = (json["status"] as? String)?.lowercased()
        if status == "ok", let goTo = json["goTo"] as? String, !goTo.isEmpty {
            return .accepted(goTo: goTo)
        }
        let errors = (json["errors"] as? [Any])?.compactMap { item -> String? in
            if let text = item as? String { return text }
            return (item as? [String: Any])?["message"] as? String
        }
        return .rejected(message: errors?.first ?? json["message"] as? String)
    }
}

/// Nieoficjalny klient Librus Synergia (przepływ OAuth client_id=46 + bramka gateway/api/2.0 na ciasteczkach).
/// Hasło wysyłane jest wyłącznie do api.librus.pl.
actor LibrusClient: TimetableProviding {
    static let synergia = URL(string: "https://synergia.librus.pl")!
    static let gateway = URL(string: "https://synergia.librus.pl/gateway/api/2.0/")!
    static let authorizationURL = URL(string: "https://api.librus.pl/OAuth/Authorization?client_id=46")!
    static let grantURL = URL(string: "https://api.librus.pl/OAuth/Authorization/Grant?client_id=46")!
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    static let sessionCookieName = "oauth_token"

    private let credentials: @Sendable () -> LibrusCredentials?
    private let session: URLSession
    private let cookieStorage: HTTPCookieStorage
    private var lookups: TimetableParser.Lookups?
    private var lookupsFetchedAt: Date?

    /// - Parameter protocolClasses: atrapy sieci w testach.
    init(
        credentials: @escaping @Sendable () -> LibrusCredentials?,
        cookieStorage: HTTPCookieStorage = .shared,
        protocolClasses: [AnyClass]? = nil
    ) {
        self.credentials = credentials
        self.cookieStorage = cookieStorage
        let configuration = URLSessionConfiguration.default
        if let protocolClasses { configuration.protocolClasses = protocolClasses }
        configuration.httpCookieStorage = cookieStorage
        configuration.httpCookieAcceptPolicy = .always
        configuration.httpShouldSetCookies = true
        configuration.timeoutIntervalForRequest = 20
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    // MARK: Dane

    func fetchLessons(weekStarts: [Date]) async throws -> [Lesson] {
        let lookups = try await currentLookups()
        var lessons: [Lesson] = []
        var anyPublished = false
        for week in weekStarts {
            do {
                let data = try await gatewayGET("Timetables", query: ["weekStart": SchoolCalendar.dayKey(week)])
                lessons += try TimetableParser.parseTimetable(data, lookups: lookups)
                anyPublished = true
            } catch LibrusError.timetableNotPublished {
                continue // np. następny tydzień jeszcze bez planu
            }
        }
        if !anyPublished { throw LibrusError.timetableNotPublished }
        return lessons
    }

    // MARK: Terminarz, ogłoszenia, wiadomości

    static let messagesInit = URL(string: "https://synergia.librus.pl/wiadomosci3")!
    static let messagesAPI = URL(string: "https://wiadomosci.librus.pl/api/")!
    private var messagesInitialized = false
    private static let inboxLog = Logger(subsystem: "com.local.period", category: "Inbox")

    func fetchSchoolData() async -> SchoolData {
        var result = SchoolData()
        let subjects = (try? await currentLookups())?.subjects ?? [:]

        // Terminarz: HomeWorks/ + kategorie (sprawdzian, kartkówka…).
        do {
            let categories = (try? await gatewayGET("HomeWorks/Categories")).map(SchoolDataParser.parseCategories) ?? [:]
            result.events = try SchoolDataParser.parseEvents(try await gatewayGET("HomeWorks/"), categories: categories, subjects: subjects)
        } catch {
            result.eventsAvailable = false
        }

        // Ogłoszenia szkoły.
        do {
            result.notices = try SchoolDataParser.parseNotices(try await gatewayGET("SchoolNotices"))
            result.noticesAvailable = true
        } catch {
            result.noticesAvailable = false
        }

        // Wiadomości: osobny serwis na tych samych ciasteczkach sesji; najpierw wejście przez Synergię.
        do {
            result.messages = try await fetchInbox()
            if let (countData, countResponse) = try? await send(request(Self.messagesAPI.appending(path: "inbox/unreadMessagesCount"))),
               countResponse.statusCode == 200 {
                result.unreadMessages = SchoolDataParser.parseUnreadCount(countData)
            }
        } catch {
            messagesInitialized = false
            result.messagesAvailable = false
            if let issue = error as? InboxIssue {
                result.inboxIssue = issue
            } else if case LibrusError.network = error {
                result.inboxIssue = .connection
            } else {
                result.inboxIssue = .response
            }
        }
        result.fetchedAt = Date()
        return result
    }

    private func fetchInbox() async throws -> [LibrusMessage] {
        let listURL = Self.messagesAPI.appending(path: "inbox/messages").appending(queryItems: [
            URLQueryItem(name: "page", value: "1"), URLQueryItem(name: "limit", value: "20"),
        ])
        for attempt in 0..<2 {
            do {
                try await openInboxSession()
                var inbox = request(listURL, referer: LibrusMessage.inboxURL)
                inbox.setValue("application/json", forHTTPHeaderField: "Accept")
                let (data, response) = try await send(inbox, followRedirects: false)
                Self.inboxLog.notice("Inbox list HTTP \(response.statusCode, privacy: .public)")
                switch response.statusCode {
                case 200: return try SchoolDataParser.parseMessages(data)
                case 300..<400: throw InboxIssue.session
                default: throw InboxIssue(status: response.statusCode)
                }
            } catch InboxIssue.session where attempt == 0 {
                messagesInitialized = false
                Self.inboxLog.notice("Renewing Synergia session before retrying inbox")
                do {
                    try await renewSession()
                } catch LibrusError.network {
                    throw InboxIssue.connection
                } catch {
                    throw InboxIssue.session
                }
            }
        }
        throw InboxIssue.session
    }

    private func openInboxSession() async throws {
        guard !messagesInitialized else { return }
        let (body, response, url) = try await followRedirects(request(Self.messagesInit), inboxFlow: true)
        let destination = url.host == "wiadomosci.librus.pl" ? "inbox" : "synergia"
        Self.inboxLog.notice("Inbox startup HTTP \(response.statusCode, privacy: .public), destination \(destination, privacy: .public)")
        guard response.statusCode == 200 else { throw InboxIssue(status: response.statusCode) }
        if String(decoding: body, as: UTF8.self).localizedCaseInsensitiveContains("Brak dostępu") {
            throw InboxIssue.unavailable
        }
        messagesInitialized = true
    }

    /// Słowniki przedmiotów, nauczycieli, sal i grup — odświeżane raz dziennie.
    private func currentLookups() async throws -> TimetableParser.Lookups {
        if let lookups, let fetched = lookupsFetchedAt, Date().timeIntervalSince(fetched) < 86_400 {
            return lookups
        }
        var result = TimetableParser.Lookups()
        result.subjects = try TimetableParser.parseSubjects(try await gatewayGET("Subjects"))
        // Pozostałe słowniki są pomocnicze — brak dostępu nie blokuje planu.
        result.teachers = (try? TimetableParser.parseTeachers(try await gatewayGET("Users"))) ?? [:]
        result.classrooms = (try? TimetableParser.parseClassrooms(try await gatewayGET("Classrooms"))) ?? [:]
        result.groups = (try? TimetableParser.parseVirtualClasses(try await gatewayGET("VirtualClasses"))) ?? [:]
        lookups = result
        lookupsFetchedAt = Date()
        return result
    }

    /// GET na bramce. Przy 401 odnawia sesję (refreshToken → pełne logowanie) i ponawia raz.
    private func gatewayGET(_ path: String, query: [String: String] = [:]) async throws -> Data {
        var components = URLComponents(url: Self.gateway.appending(path: path), resolvingAgainstBaseURL: false)
        if !query.isEmpty {
            components?.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components?.url else { throw LibrusError.unexpectedStatus(0) }

        if !sessionActive && !hasSessionCookie {
            try await login()
        }
        for attempt in 0..<2 {
            let (data, response) = try await send(request(url))
            switch response.statusCode {
            case 200:
                sessionActive = true
                return data
            case 401 where String(decoding: data, as: UTF8.self).localizedCaseInsensitiveContains("Insufficient"):
                throw LibrusError.moduleNotAvailable
            case 401 where attempt == 0:
                try await renewSession()
            case 403 where path == "Timetables":
                throw LibrusError.timetableNotPublished
            case 403:
                throw LibrusError.moduleNotAvailable
            default:
                throw LibrusError.unexpectedStatus(response.statusCode)
            }
        }
        throw LibrusError.unexpectedStatus(401)
    }

    // MARK: Sesja

    var hasSessionCookie: Bool {
        (cookieStorage.cookies(for: Self.synergia) ?? []).contains {
            $0.name == Self.sessionCookieName && ($0.expiresDate.map { $0 > Date() } ?? true)
        }
    }

    /// Sesja potwierdzona przez bramkę (także gdy Librus nie ustawił ciasteczka oauth_token).
    private var sessionActive = false

    /// Ślad ostatniego logowania (kody HTTP, hosty, ścieżki, nazwy ciasteczek — bez wartości i bez parametrów).
    private(set) var lastLoginTrace: [String] = []

    /// Sesja wygasa po ~10 min bezczynności. Najpierw `/refreshToken` (bez hasła), potem pełne logowanie.
    private func renewSession() async throws {
        sessionActive = false
        if (try? await refreshToken()) == true, await verifySession() {
            sessionActive = true
            return
        }
        try await login()
    }

    private func refreshToken() async throws -> Bool {
        let (_, response, _) = try await followRedirects(request(Self.synergia.appending(path: "refreshToken")))
        return response.statusCode == 200
    }

    /// Czy bramka uznaje nas za zalogowanych (`Auth/TokenInfo` → 200 z `UserIdentifier`).
    private func verifySession() async -> Bool {
        guard let (data, response) = try? await send(request(Self.gateway.appending(path: "Auth/TokenInfo"))) else { return false }
        trace(response, note: "TokenInfo")
        guard response.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return json["UserIdentifier"] != nil
    }

    /// Przepływ logowania (stan na 2026): portalRodzina → strona autoryzacji → formularz → przekierowania → sesja.
    func login() async throws {
        guard let credentials = credentials() else { throw LibrusError.missingCredentials }
        lastLoginTrace = []
        sessionActive = false

        // 1–2. Start z Synergii: przekierowania na api.librus.pl/OAuth/Authorization (z parametrem state).
        var portal = URLComponents(url: Self.synergia.appending(path: "loguj/portalRodzina"), resolvingAgainstBaseURL: false)
        portal?.queryItems = [URLQueryItem(name: "v", value: String(Int(Date().timeIntervalSince1970)))]
        guard let portalURL = portal?.url else { throw LibrusError.loginFailed("URL") }
        let (portalBody, _, authorizationPage) = try await followRedirects(request(portalURL))
        if Self.containsCaptcha(portalBody) { throw LibrusError.captchaRequired }

        // 3. Formularz logowania.
        var post = request(Self.authorizationURL, referer: authorizationPage)
        post.httpMethod = "POST"
        post.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        post.setValue("application/json, text/javascript, */*; q=0.01", forHTTPHeaderField: "Accept")
        post.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        post.setValue("https://api.librus.pl", forHTTPHeaderField: "Origin")
        post.httpBody = Self.formEncode(["action": "login", "login": credentials.login, "pass": credentials.password])
        let (loginBody, loginResponse) = try await sendStoringCookies(post)
        trace(loginResponse, note: "formularz")
        if Self.containsCaptcha(loginBody) { throw LibrusError.captchaRequired }

        let goTo: String
        switch LoginResponse.parse(loginBody) {
        case let .accepted(path):
            goTo = path
        case .rejected where [200, 401, 403].contains(loginResponse.statusCode):
            throw LibrusError.invalidCredentials
        case .rejected:
            throw LibrusError.loginFailed("HTTP \(loginResponse.statusCode)")
        }

        // 4. Łańcuch przekierowań (2FA → PerformLogin → Grant → powrót do Synergii z code i state).
        guard let next = URL(string: goTo, relativeTo: Self.authorizationURL)?.absoluteURL else {
            throw LibrusError.loginFailed("goTo")
        }
        var (body, response, lastURL) = try await followRedirects(request(next, referer: authorizationPage))
        if Self.containsCaptcha(body) { throw LibrusError.captchaRequired }

        // 4b. Librus bywa, że kończy na stronie HTML (200) zamiast przekierowania — np. PerformLogin
        // przekierowuje skryptem/formularzem albo zapora (cookiesession1) najpierw zwraca stronę-wyzwanie.
        // Robimy to, co zrobiłaby przeglądarka: idziemy za wskazówką ze strony, ponawiamy raz, a na końcu próbujemy Grant.
        var retriedSameURL = false
        var triedGrant = false
        for _ in 0..<4 {
            guard lastURL.host == "api.librus.pl", response.statusCode == 200 else { break }
            let html = String(decoding: body, as: UTF8.self)
            lastLoginTrace.append("  ↳ strona \(lastURL.path): " + HTMLHints.summary(of: html, baseURL: lastURL))

            let nextRequest: URLRequest
            if let step = HTMLHints.nextStep(in: html, baseURL: lastURL) {
                switch step {
                case let .get(url):
                    nextRequest = request(url, referer: lastURL)
                case let .post(url, fields):
                    var post = request(url, referer: lastURL)
                    post.httpMethod = "POST"
                    post.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                    post.setValue("https://api.librus.pl", forHTTPHeaderField: "Origin")
                    post.httpBody = Self.formEncode(fields)
                    nextRequest = post
                }
            } else if !retriedSameURL {
                retriedSameURL = true // np. zapora ustawiła cookiesession1 i przy drugim podejściu przepuszcza
                nextRequest = request(lastURL, referer: lastURL)
            } else if !triedGrant {
                triedGrant = true
                nextRequest = request(Self.grantURL, referer: lastURL)
            } else {
                break
            }
            (body, response, lastURL) = try await followRedirects(nextRequest)
            if Self.containsCaptcha(body) { throw LibrusError.captchaRequired }
        }

        // 5. Sukces = ciasteczko oauth_token albo sesja potwierdzona przez bramkę.
        if await isLoggedIn() {
            sessionActive = true
            return
        }
        // Niektóre konta dostają oauth_token dopiero z /refreshToken.
        if (try? await refreshToken()) == true, await isLoggedIn() {
            sessionActive = true
            return
        }
        throw LibrusError.loginFailed(String(localized: "brak ciasteczka sesji"))
    }

    private func isLoggedIn() async -> Bool {
        if hasSessionCookie { return true }
        return await verifySession()
    }

    /// Diagnostyka do zgłoszenia problemu — bez haseł, wartości ciasteczek i parametrów URL.
    func diagnostics() -> String {
        let cookies = (cookieStorage.cookies ?? [])
            .filter { $0.domain.contains("librus.pl") }
            .map { "\($0.name)@\($0.domain)\($0.path)" }
            .sorted()
        return (["Trasa logowania:"] + lastLoginTrace + ["Ciasteczka po logowaniu: " + (cookies.isEmpty ? "brak" : cookies.joined(separator: ", "))])
            .joined(separator: "\n")
    }

    private func trace(_ response: HTTPURLResponse, note: String? = nil) {
        let url = response.url
        let cookieNames = HTTPCookie.cookies(
            withResponseHeaderFields: response.allHeaderFields as? [String: String] ?? [:],
            for: url ?? Self.synergia
        ).map(\.name)
        var line = "\(response.statusCode) \(url?.host ?? "?")\(url?.path ?? "")"
        if let note { line += " (\(note))" }
        if !cookieNames.isEmpty { line += " [ustawia: \(cookieNames.joined(separator: ", "))]" }
        lastLoginTrace.append(line)
    }

    // MARK: Przekierowania

    /// Idzie za przekierowaniami ręcznie (maks. 15), zapisując ciasteczka z każdej odpowiedzi — także z 302 między domenami.
    /// Zwraca treść i odpowiedź ostatniego kroku oraz jego URL.
    private func followRedirects(_ first: URLRequest, inboxFlow: Bool = false) async throws -> (Data, HTTPURLResponse, URL) {
        var current = first
        for _ in 0..<15 {
            let (data, response) = try await sendStoringCookies(current)
            if !inboxFlow { trace(response) }
            guard (300..<400).contains(response.statusCode),
                  let location = response.value(forHTTPHeaderField: "Location"),
                  let base = current.url,
                  let next = URL(string: location, relativeTo: base)?.absoluteURL else {
                return (data, response, current.url ?? Self.synergia)
            }
            if inboxFlow {
                guard let secureURL = Self.secureInboxRedirect(next) else {
                    let scheme = next.scheme?.lowercased()
                    let transport = scheme == "http" || scheme == "https" ? scheme ?? "other" : "other"
                    let domain = next.host?.split(separator: ".").suffix(2).joined(separator: ".") ?? ""
                    let destination = ["librus.pl", "librus.com.pl"].contains(domain) ? domain : "external"
                    Self.inboxLog.notice("Inbox redirect stopped: transport \(transport, privacy: .public), destination \(destination, privacy: .public)")
                    throw InboxIssue.session
                }
                // Odrębne hosty nie potrzebują parametrów poprzedniego kroku autoryzacji.
                current = request(secureURL, referer: secureURL.host == base.host ? base : nil)
            } else {
                current = request(next, referer: base)
            }
        }
        throw LibrusError.loginFailed(String(localized: "za dużo przekierowań"))
    }

    static func secureInboxRedirect(_ url: URL) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.user == nil, parts.password == nil, let host = parts.host?.lowercased(),
              host == "librus.pl" || host.hasSuffix(".librus.pl") else { return nil }

        switch parts.scheme?.lowercased() {
        case "https" where parts.port == nil || parts.port == 443:
            return url
        case "http" where parts.port == nil || parts.port == 80:
            parts.scheme = "https"
            parts.port = nil
            return parts.url
        default:
            return nil
        }
    }

    /// Wysyła żądanie bez automatycznych przekierowań i jawnie zapisuje ciasteczka z odpowiedzi.
    private func sendStoringCookies(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await send(request, followRedirects: false)
        if let url = response.url ?? request.url,
           let headers = response.allHeaderFields as? [String: String] {
            let cookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: url)
            if !cookies.isEmpty {
                cookieStorage.setCookies(cookies, for: url, mainDocumentURL: nil)
            }
        }
        return (data, response)
    }

    /// Usuwa ciasteczka sesji Librusa (wylogowanie). `DeviceCookie` zostaje — pomaga uniknąć captchy.
    func logout() {
        sessionActive = false
        for cookie in cookieStorage.cookies ?? [] where cookie.domain.contains("librus.pl") && cookie.name != "DeviceCookie" {
            cookieStorage.deleteCookie(cookie)
        }
        lookups = nil
        lookupsFetchedAt = nil
        messagesInitialized = false
    }

    // MARK: HTTP

    private func request(_ url: URL, referer: URL? = nil) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("pl-PL,pl;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        if let referer { request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer") }
        return request
    }

    private func send(_ request: URLRequest, followRedirects: Bool = true) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = followRedirects
                ? try await session.data(for: request)
                : try await session.data(for: request, delegate: RedirectBlocker.shared)
            guard let http = response as? HTTPURLResponse else { throw LibrusError.unexpectedStatus(0) }
            return (data, http)
        } catch let error as LibrusError {
            throw error
        } catch {
            throw LibrusError.network(error.localizedDescription)
        }
    }

    static func containsCaptcha(_ data: Data) -> Bool {
        let body = String(decoding: data.prefix(200_000), as: UTF8.self).lowercased()
        return ["g-recaptcha", "hcaptcha", "recaptcha/api"].contains { body.contains($0) }
    }

    static func formEncode(_ fields: [String: String]) -> Data {
        // Tylko ASCII bez kodowania — polskie znaki w haśle muszą trafić jako UTF-8 %XX.
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._*")
        let body = fields.sorted { $0.key < $1.key }.map { key, value in
            let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let encodedValue = (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)
            return "\(encodedKey)=\(encodedValue)"
        }.joined(separator: "&")
        return Data(body.utf8)
    }
}

/// Blokuje automatyczne przekierowania — przy logowaniu idziemy za nimi ręcznie.
final class RedirectBlocker: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = RedirectBlocker()

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
