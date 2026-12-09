import Foundation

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

        if !hasSessionCookie {
            try await login()
        }
        for attempt in 0..<2 {
            let (data, response) = try await send(request(url))
            switch response.statusCode {
            case 200:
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

    /// Sesja wygasa po ~10 min bezczynności. Najpierw `/refreshToken` (bez hasła), potem pełne logowanie.
    private func renewSession() async throws {
        if let (_, response) = try? await send(request(Self.synergia.appending(path: "refreshToken"))),
           response.statusCode == 200, hasSessionCookie {
            return
        }
        try await login()
    }

    /// Przepływ logowania (stan na 2026): portalRodzina → strona autoryzacji → formularz → przekierowania → ciasteczko oauth_token.
    func login() async throws {
        guard let credentials = credentials() else { throw LibrusError.missingCredentials }

        // 1–2. Start z Synergii: przekierowanie na api.librus.pl/OAuth/Authorization z parametrem state.
        var portal = URLComponents(url: Self.synergia.appending(path: "loguj/portalRodzina"), resolvingAgainstBaseURL: false)
        portal?.queryItems = [URLQueryItem(name: "v", value: String(Int(Date().timeIntervalSince1970)))]
        guard let portalURL = portal?.url else { throw LibrusError.loginFailed("URL") }
        let (portalBody, portalResponse) = try await send(request(portalURL))
        if Self.containsCaptcha(portalBody) { throw LibrusError.captchaRequired }
        let referer = portalResponse.url ?? Self.authorizationURL

        // 3. Formularz logowania.
        var post = request(Self.authorizationURL)
        post.httpMethod = "POST"
        post.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        post.setValue("application/json, text/javascript, */*; q=0.01", forHTTPHeaderField: "Accept")
        post.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        post.setValue("https://api.librus.pl", forHTTPHeaderField: "Origin")
        post.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
        post.httpBody = Self.formEncode(["action": "login", "login": credentials.login, "pass": credentials.password])
        let (loginBody, loginResponse) = try await send(post)
        if Self.containsCaptcha(loginBody) { throw LibrusError.captchaRequired }

        let goTo: String
        switch LoginResponse.parse(loginBody) {
        case let .accepted(path):
            goTo = path
        case .rejected where loginResponse.statusCode == 200 || loginResponse.statusCode == 401 || loginResponse.statusCode == 403:
            throw LibrusError.invalidCredentials
        case .rejected:
            throw LibrusError.loginFailed("HTTP \(loginResponse.statusCode)")
        }

        // 4. Łańcuch przekierowań (2FA → PerformLogin → Grant → powrót do Synergii z code i state).
        guard let next = URL(string: goTo, relativeTo: Self.authorizationURL)?.absoluteURL else {
            throw LibrusError.loginFailed("goTo")
        }
        let (finalBody, _) = try await send(request(next, referer: referer))
        if Self.containsCaptcha(finalBody) { throw LibrusError.captchaRequired }

        guard hasSessionCookie else {
            throw LibrusError.loginFailed(String(localized: "brak ciasteczka sesji"))
        }
    }

    /// Usuwa ciasteczka sesji Librusa (wylogowanie). `DeviceCookie` zostaje — pomaga uniknąć captchy.
    func logout() {
        for cookie in cookieStorage.cookies ?? [] where cookie.domain.contains("librus.pl") && cookie.name != "DeviceCookie" {
            cookieStorage.deleteCookie(cookie)
        }
        lookups = nil
        lookupsFetchedAt = nil
    }

    // MARK: HTTP

    private func request(_ url: URL, referer: URL? = nil) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("pl-PL,pl;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        if let referer { request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer") }
        return request
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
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
