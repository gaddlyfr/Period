import XCTest
@testable import Dzwonek

/// Atrapa serwera Librusa (URLProtocol). Odpowiedzi wg przepływu z 2026 r.
final class FakeLibrus: URLProtocol {
    struct Logged { let method: String; let url: URL; let body: String }

    static var log: [Logged] = []
    static var storage: HTTPCookieStorage?
    static var acceptedPassword = "tajne-hasło"
    static var expireSessionOnFirstTimetable = false
    static var refreshWorks = true
    static var timetableData = Data()

    /// Jak kończy się logowanie po formularzu.
    enum ChainMode {
        /// 2FA od razu daje sesję (najprostszy wariant).
        case direct
        /// 302 → PerformLogin → 302 → Synergia z code/state → 200 z Set-Cookie oauth_token (jak w prawdziwym Librusie).
        case redirectsWithSetCookie
        /// Łańcuch daje tylko DZIENNIKSID; oauth_token nie przychodzi, ale bramka uznaje sesję (TokenInfo 200).
        case noOauthTokenButGatewayAccepts
        /// Łańcuch daje tylko DZIENNIKSID, a oauth_token przychodzi dopiero z /refreshToken.
        case oauthTokenOnlyFromRefresh
        /// Nic nie działa.
        case broken
    }
    static var chainMode = ChainMode.direct
    static var gatewaySessionValid = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    private func bodyString() -> String {
        if let data = request.httpBody { return String(decoding: data, as: UTF8.self) }
        guard let stream = request.httpBodyStream else { return "" }
        stream.open(); defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Dekoduje formularz jak serwer (application/x-www-form-urlencoded).
    static func formFields(_ body: String) -> [String: String] {
        var fields: [String: String] = [:]
        for pair in body.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            let decode = { (value: String) in value.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? value }
            fields[decode(parts[0])] = decode(parts[1])
        }
        return fields
    }

    private static func setSessionCookie() {
        let cookie = HTTPCookie(properties: [
            .domain: "synergia.librus.pl", .path: "/", .name: "oauth_token", .value: UUID().uuidString,
            .secure: "TRUE", .expires: Date().addingTimeInterval(600),
        ])!
        storage?.setCookie(cookie)
    }

    private static func dropSessionCookie() {
        storage?.cookies?.filter { $0.name == "oauth_token" }.forEach { storage?.deleteCookie($0) }
    }

    override func startLoading() {
        guard let url = request.url else { return }
        let body = bodyString()
        Self.log.append(Logged(method: request.httpMethod ?? "GET", url: url, body: body))

        var status = 200
        var data = Data()
        var headers = ["Content-Type": "application/json"]
        func redirect(_ location: String, cookie: String? = nil) {
            status = 302
            headers["Location"] = location
            if let cookie { headers["Set-Cookie"] = cookie }
        }
        let sessionCookie = "oauth_token=\(UUID().uuidString); Path=/; Max-Age=600; Secure; HttpOnly"
        switch (url.host ?? "", url.path) {
        case ("api.librus.pl", "/OAuth/Authorization") where request.httpMethod == "POST":
            if Self.formFields(body)["pass"] == Self.acceptedPassword {
                data = Data(#"{"status":"ok","goTo":"/OAuth/Authorization/2FA?client_id=46"}"#.utf8)
            } else {
                data = Data(#"{"status":"error","errors":[{"message":"Nieprawidłowe dane"}]}"#.utf8)
            }
        case ("api.librus.pl", "/OAuth/Authorization/2FA"):
            switch Self.chainMode {
            case .direct:
                Self.setSessionCookie()
                data = Data("<html>ok</html>".utf8)
            case .redirectsWithSetCookie, .noOauthTokenButGatewayAccepts, .oauthTokenOnlyFromRefresh, .broken:
                redirect("/OAuth/Authorization/PerformLogin?client_id=46", cookie: "oauth_state=abc; Path=/OAuth")
            }
        case ("api.librus.pl", "/OAuth/Authorization/PerformLogin"):
            redirect("https://synergia.librus.pl/loguj/portalRodzina?code=SECRETCODE&state=abc")
        case ("synergia.librus.pl", "/loguj/portalRodzina") where url.query?.contains("code=") == true:
            switch Self.chainMode {
            case .redirectsWithSetCookie:
                redirect("/uczen/index", cookie: sessionCookie)
            case .noOauthTokenButGatewayAccepts:
                Self.gatewaySessionValid = true
                redirect("/uczen/index", cookie: "DZIENNIKSID=L01~x; Path=/; Secure")
            case .oauthTokenOnlyFromRefresh, .broken:
                redirect("/uczen/index", cookie: "DZIENNIKSID=L01~x; Path=/; Secure")
            case .direct:
                break
            }
        case ("synergia.librus.pl", "/loguj/portalRodzina"):
            data = Data("<html>login</html>".utf8)
        case ("synergia.librus.pl", "/uczen/index"):
            data = Data("<html>Synergia</html>".utf8)
        case ("synergia.librus.pl", "/refreshToken"):
            if Self.chainMode == .oauthTokenOnlyFromRefresh || (Self.refreshWorks && Self.chainMode != .broken) {
                headers["Set-Cookie"] = sessionCookie
            } else {
                redirect("https://synergia.librus.pl/loguj")
            }
        case ("synergia.librus.pl", "/gateway/api/2.0/Auth/TokenInfo"):
            let hasToken = Self.storage?.cookies(for: URL(string: "https://synergia.librus.pl")!)?.contains { $0.name == "oauth_token" } ?? false
            if hasToken || Self.gatewaySessionValid {
                data = Data(#"{"UserIdentifier":"123u","Code":"ok"}"#.utf8)
            } else {
                status = 401
            }
        case ("synergia.librus.pl", let path) where path.hasPrefix("/gateway/api/2.0/"):
            let endpoint = String(path.dropFirst("/gateway/api/2.0/".count))
            switch endpoint {
            case "Subjects": data = Data(#"{"Subjects":[{"Id":"10","Name":"Matematyka"}]}"#.utf8)
            case "Users": data = Data(#"{"Users":[{"Id":"100","FirstName":"Anna","LastName":"Nowak"}]}"#.utf8)
            case "Classrooms": data = Data(#"{"Classrooms":[{"Id":"5","Symbol":"12"}]}"#.utf8)
            case "VirtualClasses": status = 403
            case _ where !(Self.storage?.cookies(for: URL(string: "https://synergia.librus.pl")!)?.contains { $0.name == "oauth_token" } ?? false) && !Self.gatewaySessionValid:
                status = 401
            case "Timetables":
                if Self.expireSessionOnFirstTimetable {
                    Self.expireSessionOnFirstTimetable = false
                    Self.dropSessionCookie()
                    status = 401
                } else if url.query?.contains("2026-12-14") == true {
                    status = 403 // następny tydzień jeszcze bez planu
                } else {
                    data = Self.timetableData
                }
            default: status = 404
            }
        default:
            status = 404
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class LibrusClientFlowTests: XCTestCase {
    private var storage: HTTPCookieStorage!
    private let monday = SchoolCalendar.date(fromDayKey: "2026-12-07")!
    private let nextMonday = SchoolCalendar.date(fromDayKey: "2026-12-14")!

    override func setUp() {
        storage = HTTPCookieStorage.sharedCookieStorage(forGroupContainerIdentifier: "dzwonek-tests-\(UUID().uuidString)")
        storage.cookies?.forEach { storage.deleteCookie($0) }
        FakeLibrus.storage = storage
        FakeLibrus.log = []
        FakeLibrus.expireSessionOnFirstTimetable = false
        FakeLibrus.refreshWorks = true
        FakeLibrus.chainMode = .direct
        FakeLibrus.gatewaySessionValid = false
        FakeLibrus.timetableData = Data(#"""
        {"Timetable":{"2026-12-07":[[],[{"LessonNo":"1","HourFrom":"08:00","HourTo":"08:45","Subject":{"Id":"10"},"Teacher":{"Id":"100"},"Classroom":{"Id":"5"},"IsCanceled":false,"IsSubstitutionClass":false}]]}}
        """#.utf8)
    }

    private func client(password: String = FakeLibrus.acceptedPassword) -> LibrusClient {
        LibrusClient(credentials: { LibrusCredentials(login: "1234567u", password: password) },
                     cookieStorage: storage, protocolClasses: [FakeLibrus.self])
    }

    func testFullLoginAndFetch() async throws {
        let lessons = try await client().fetchLessons(weekStarts: [monday, nextMonday])
        XCTAssertEqual(lessons.map(\.subject), ["Matematyka"])
        XCTAssertEqual(lessons.first?.teacher, "Anna Nowak")
        XCTAssertEqual(lessons.first?.classroom, "12")

        let steps = FakeLibrus.log.map { "\($0.method) \($0.url.host ?? "")\($0.url.path)" }
        XCTAssertEqual(Array(steps.prefix(3)), [
            "GET synergia.librus.pl/loguj/portalRodzina",
            "POST api.librus.pl/OAuth/Authorization",
            "GET api.librus.pl/OAuth/Authorization/2FA",
        ])
        let post = try XCTUnwrap(FakeLibrus.log.first { $0.method == "POST" })
        XCTAssertTrue(post.body.contains("action=login"))
        XCTAssertTrue(post.body.contains("login=1234567u"))
        XCTAssertEqual(post.url.query, "client_id=46")
        // Hasło idzie wyłącznie do api.librus.pl.
        let password = "pass="
        XCTAssertTrue(FakeLibrus.log.filter { $0.body.contains(password) }.allSatisfy { $0.url.host == "api.librus.pl" })
    }

    func testExpiredSessionIsRefreshedWithoutPassword() async throws {
        let client = client()
        _ = try await client.fetchLessons(weekStarts: [monday])
        FakeLibrus.log = []
        FakeLibrus.expireSessionOnFirstTimetable = true

        let lessons = try await client.fetchLessons(weekStarts: [monday])
        XCTAssertEqual(lessons.count, 1)
        let paths = FakeLibrus.log.map(\.url.path)
        XCTAssertTrue(paths.contains("/refreshToken"))
        XCTAssertFalse(paths.contains("/OAuth/Authorization"), "Odnowienie przez refreshToken, bez ponownego hasła")
    }

    func testFallsBackToPasswordLoginWhenRefreshFails() async throws {
        let client = client()
        _ = try await client.fetchLessons(weekStarts: [monday])
        FakeLibrus.log = []
        FakeLibrus.expireSessionOnFirstTimetable = true
        FakeLibrus.refreshWorks = false

        let lessons = try await client.fetchLessons(weekStarts: [monday])
        XCTAssertEqual(lessons.count, 1)
        XCTAssertTrue(FakeLibrus.log.contains { $0.method == "POST" && $0.url.path == "/OAuth/Authorization" })
    }

    func testWrongPasswordIsReported() async {
        do {
            _ = try await client(password: "złe").fetchLessons(weekStarts: [monday])
            XCTFail("Powinno rzucić błąd")
        } catch {
            XCTAssertEqual(error as? LibrusError, .invalidCredentials)
        }
        XCTAssertFalse(FakeLibrus.log.contains { $0.url.path.hasPrefix("/gateway") }, "Bez sesji nie pytamy o dane")
    }

    func testNoPublishedTimetable() async {
        do {
            _ = try await client().fetchLessons(weekStarts: [nextMonday])
            XCTFail("Powinno rzucić błąd")
        } catch {
            XCTAssertEqual(error as? LibrusError, .timetableNotPublished)
        }
    }

    func testLogoutKeepsDeviceCookie() async throws {
        let client = client()
        _ = try await client.fetchLessons(weekStarts: [monday])
        storage.setCookie(HTTPCookie(properties: [.domain: "api.librus.pl", .path: "/OAuth", .name: "DeviceCookie", .value: "x",
                                                  .expires: Date().addingTimeInterval(86_400)])!)
        await client.logout()
        let names = Set((storage.cookies ?? []).map(\.name))
        XCTAssertFalse(names.contains("oauth_token"))
        XCTAssertTrue(names.contains("DeviceCookie"))
        let hasSession = await client.hasSessionCookie
        XCTAssertFalse(hasSession)
    }

    // MARK: Warianty końca logowania (przyczyna „brak ciasteczka sesji”)

    func testRealisticRedirectChainStoresCookiesFromRedirects() async throws {
        FakeLibrus.chainMode = .redirectsWithSetCookie
        let client = client()
        try await client.login()
        let hasSession = await client.hasSessionCookie
        XCTAssertTrue(hasSession, "oauth_token z nagłówka Set-Cookie odpowiedzi 302 musi zostać zapisany")
        let lessons = try await client.fetchLessons(weekStarts: [monday])
        XCTAssertEqual(lessons.count, 1)
        let paths = FakeLibrus.log.map(\.url.path)
        XCTAssertTrue(paths.contains("/OAuth/Authorization/PerformLogin"))
        XCTAssertTrue(paths.contains("/uczen/index"), "Przekierowania śledzone do końca")
    }

    func testLoginSucceedsWhenGatewayAcceptsSessionWithoutOauthToken() async throws {
        FakeLibrus.chainMode = .noOauthTokenButGatewayAccepts
        let client = client()
        try await client.login()
        let lessons = try await client.fetchLessons(weekStarts: [monday])
        XCTAssertEqual(lessons.count, 1)
        XCTAssertEqual(FakeLibrus.log.filter { $0.method == "POST" }.count, 1, "Bez ponownego logowania przy każdym żądaniu")
    }

    func testLoginSucceedsWhenOauthTokenComesFromRefresh() async throws {
        FakeLibrus.chainMode = .oauthTokenOnlyFromRefresh
        let client = client()
        try await client.login()
        let hasSession = await client.hasSessionCookie
        XCTAssertTrue(hasSession)
    }

    func testBrokenLoginReportsDiagnosticsWithoutSecrets() async throws {
        FakeLibrus.chainMode = .broken
        let client = client()
        do {
            try await client.login()
            XCTFail("Powinno rzucić błąd")
        } catch {
            XCTAssertEqual(error as? LibrusError, .loginFailed("brak ciasteczka sesji"))
        }
        let report = await client.diagnostics()
        XCTAssertTrue(report.contains("302 api.librus.pl/OAuth/Authorization/2FA"))
        XCTAssertTrue(report.contains("DZIENNIKSID"))
        XCTAssertTrue(report.contains("TokenInfo"))
        XCTAssertFalse(report.contains(FakeLibrus.acceptedPassword), "Bez hasła")
        XCTAssertFalse(report.contains("SECRETCODE"), "Bez parametrów URL (code/state)")
        XCTAssertFalse(report.contains("L01~x"), "Bez wartości ciasteczek")
        XCTAssertFalse(report.contains("1234567u"), "Bez loginu")
    }
}
