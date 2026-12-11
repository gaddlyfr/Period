import XCTest
@testable import Period

/// Atrapa serwera Librusa (URLProtocol). Odpowiedzi wg przepływu z 2026 r.
final class FakeLibrus: URLProtocol {
    struct Logged { let method: String; let url: URL; let body: String }

    static var log: [Logged] = []
    static var storage: HTTPCookieStorage?
    static var acceptedPassword = "tajne-hasło"
    static var expireSessionOnFirstTimetable = false
    static var refreshWorks = true
    static var timetableData = Data()
    static var messagesStatus = 200
    static var messagesRequireSessionRenewal = false
    static var messagesUsePortalRedirect = false
    static var messagesInitStatus = 200
    static var noticesStatus = 200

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
        /// Jak u użytkownika: 2FA → 302 → PerformLogin zwraca 200 (HTML) + cookiesession1. Warianty dalszego ciągu:
        case performLoginScriptRedirect      // <script>window.location.href = "/OAuth/Authorization/Grant…"</script>
        case performLoginAutoSubmitForm      // <form method="post" action="Grant"> z ukrytymi polami
        case performLoginFirewallChallenge   // pierwsza odpowiedź to wyzwanie zapory; ponowienie → 302 Grant
        case performLoginDeadEnd             // strona bez wskazówek; dopiero Grant prowadzi dalej
        /// Nic nie działa.
        case broken
    }
    static var chainMode = ChainMode.direct
    static var gatewaySessionValid = false
    static var performLoginHits = 0
    static var grantBody = ""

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
            default:
                redirect("/OAuth/Authorization/PerformLogin?client_id=46", cookie: "oauth_state=abc; Path=/OAuth")
            }
        case ("api.librus.pl", "/OAuth/Authorization/PerformLogin"):
            Self.performLoginHits += 1
            headers["Set-Cookie"] = "cookiesession1=678B28C1; Path=/; HttpOnly"
            headers["Content-Type"] = "text/html"
            switch Self.chainMode {
            case .performLoginScriptRedirect:
                data = Data(#"<html><head><title>Librus</title></head><body><script>window.location.href = "/OAuth/Authorization/Grant?client_id=46";</script></body></html>"#.utf8)
            case .performLoginAutoSubmitForm:
                data = Data(#"<html><body onload="document.forms[0].submit()"><form method="post" action="/OAuth/Authorization/Grant?client_id=46"><input type="hidden" name="token" value="T&amp;1"><input type="submit" value="Dalej"></form></body></html>"#.utf8)
            case .performLoginFirewallChallenge:
                if Self.performLoginHits == 1 {
                    data = Data("<html><title>Please wait</title><body>FortiWeb challenge</body></html>".utf8)
                } else {
                    headers["Content-Type"] = "application/json"
                    redirect("/OAuth/Authorization/Grant?client_id=46")
                }
            case .performLoginDeadEnd:
                data = Data("<html><title>Librus Rodzina</title><body>OK</body></html>".utf8)
            default:
                redirect("https://synergia.librus.pl/loguj/portalRodzina?code=SECRETCODE&state=abc")
            }
        case ("api.librus.pl", "/OAuth/Authorization/Grant"):
            Self.grantBody = body
            redirect("https://synergia.librus.pl/loguj/portalRodzina?code=SECRETCODE&state=abc")
        case ("synergia.librus.pl", "/loguj/portalRodzina") where url.query?.contains("code=") == true:
            switch Self.chainMode {
            case .redirectsWithSetCookie, .performLoginScriptRedirect, .performLoginAutoSubmitForm,
                 .performLoginFirewallChallenge, .performLoginDeadEnd:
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
            case "HomeWorks/Categories":
                data = Data(#"{"Categories":[{"Id":"1","Name":"sprawdzian"},{"Id":"2","Name":"kartkówka"}]}"#.utf8)
            case "HomeWorks/", "HomeWorks":
                data = Data(#"{"HomeWorks":[{"Id":77,"Content":"Funkcje","Date":"2026-12-09","Category":{"Id":"1"},"LessonNo":"3","Subject":{"Id":"10"},"AddDate":"2026-12-01 10:00:00"},{"Id":78,"Content":"","Date":"2026-12-10","Category":{"Id":"2"}}]}"#.utf8)
            case "SchoolNotices":
                status = Self.noticesStatus
                data = Data(#"{"SchoolNotices":[{"Id":"n1","Subject":"Apel","Content":"<p>Apel o&nbsp;9:00</p>","CreationDate":"2026-12-08 08:00:00","WasRead":false}]}"#.utf8)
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
        case ("synergia.librus.pl", "/wiadomosci3"):
            if Self.messagesUsePortalRedirect {
                redirect("https://portal.librus.pl/portal-poczty")
            } else {
                status = Self.messagesInitStatus
                data = Data("<html>wiadomości</html>".utf8)
            }
        case ("portal.librus.pl", "/portal-poczty"):
            redirect("https://wiadomosci.librus.pl/nowy/inbox")
        case ("wiadomosci.librus.pl", "/nowy/inbox"):
            data = Data("<html>wiadomości</html>".utf8)
        case ("wiadomosci.librus.pl", "/api/inbox/messages"):
            status = Self.messagesRequireSessionRenewal && !Self.log.contains { $0.url.path == "/refreshToken" }
                ? 401 : Self.messagesStatus
            let body = Data("Proszę o zgody.".utf8).base64EncodedString()
            data = Data(#"{"data":[{"messageId":"m9","senderFirstName":"Anna","senderLastName":"Nowak","topic":"Wycieczka","content":"\#(body)","sendDate":"2026-12-08 12:00:00","readDate":null,"isAnyFileAttached":true}]}"#.utf8)
        case ("wiadomosci.librus.pl", "/api/inbox/unreadMessagesCount"):
            data = Data(#"{"data":{"inbox":4,"notes":0}}"#.utf8)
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
        storage = HTTPCookieStorage.sharedCookieStorage(forGroupContainerIdentifier: "period-tests-\(UUID().uuidString)")
        storage.cookies?.forEach { storage.deleteCookie($0) }
        FakeLibrus.storage = storage
        FakeLibrus.log = []
        FakeLibrus.expireSessionOnFirstTimetable = false
        FakeLibrus.refreshWorks = true
        FakeLibrus.chainMode = .direct
        FakeLibrus.gatewaySessionValid = false
        FakeLibrus.performLoginHits = 0
        FakeLibrus.grantBody = ""
        FakeLibrus.messagesStatus = 200
        FakeLibrus.messagesRequireSessionRenewal = false
        FakeLibrus.messagesUsePortalRedirect = false
        FakeLibrus.messagesInitStatus = 200
        FakeLibrus.noticesStatus = 200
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

    // MARK: PerformLogin zwraca 200 (przypadek z prawdziwego Librusa, grudzień 2026)

    private func assertLoginReachesSession(_ mode: FakeLibrus.ChainMode, file: StaticString = #filePath, line: UInt = #line) async throws {
        FakeLibrus.chainMode = mode
        let client = client()
        try await client.login()
        let hasSession = await client.hasSessionCookie
        XCTAssertTrue(hasSession, "\(mode)", file: file, line: line)
        XCTAssertTrue(FakeLibrus.log.contains { $0.url.path == "/OAuth/Authorization/Grant" }, "Grant osiągnięty", file: file, line: line)
        let report = await client.diagnostics()
        XCTAssertTrue(report.contains("↳ strona /OAuth/Authorization/PerformLogin"), file: file, line: line)
        XCTAssertTrue(report.contains("cookiesession1"), file: file, line: line)
    }

    func testPerformLoginScriptRedirect() async throws {
        try await assertLoginReachesSession(.performLoginScriptRedirect)
    }

    func testPerformLoginAutoSubmitForm() async throws {
        try await assertLoginReachesSession(.performLoginAutoSubmitForm)
        XCTAssertEqual(FakeLibrus.formFields(FakeLibrus.grantBody)["token"], "T&1", "Ukryte pola formularza (z encjami HTML) wysłane")
    }

    func testPerformLoginFirewallChallengeRetried() async throws {
        try await assertLoginReachesSession(.performLoginFirewallChallenge)
        XCTAssertEqual(FakeLibrus.performLoginHits, 2, "Jedno ponowienie po wyzwaniu zapory")
    }

    func testPerformLoginDeadEndFallsBackToGrant() async throws {
        try await assertLoginReachesSession(.performLoginDeadEnd)
    }
}

final class HTMLHintsTests: XCTestCase {
    let base = URL(string: "https://api.librus.pl/OAuth/Authorization/PerformLogin?client_id=46")!

    func testMetaRefreshAndScripts() {
        XCTAssertEqual(HTMLHints.nextStep(in: #"<meta http-equiv="refresh" content="0; url=/OAuth/Authorization/Grant?client_id=46&amp;x=1">"#, baseURL: base),
                       .get(URL(string: "https://api.librus.pl/OAuth/Authorization/Grant?client_id=46&x=1")!))
        XCTAssertEqual(HTMLHints.nextStep(in: #"<script>location.replace('https://synergia.librus.pl/loguj/portalRodzina?code=1')</script>"#, baseURL: base),
                       .get(URL(string: "https://synergia.librus.pl/loguj/portalRodzina?code=1")!))
        XCTAssertEqual(HTMLHints.nextStep(in: #"<script>top.location = "\/OAuth\/Authorization\/Grant"</script>"#, baseURL: base),
                       .get(URL(string: "https://api.librus.pl/OAuth/Authorization/Grant")!))
    }

    func testNeverLeavesLibrusAndIgnoresHumanForms() {
        XCTAssertNil(HTMLHints.nextStep(in: #"<script>window.location.href = "https://evil.example.com/x"</script>"#, baseURL: base))
        XCTAssertNil(HTMLHints.nextStep(in: #"<form method="post" action="/OAuth/Authorization/2FA"><input type="text" name="code"><input type="submit"></form>"#, baseURL: base),
                     "Formularz z polem do wpisania (np. kod 2FA) nie jest wysyłany automatycznie")
        XCTAssertNil(HTMLHints.nextStep(in: "<html><body>Witaj</body></html>", baseURL: base))
    }

    func testSummaryHasNoQueryValues() {
        let summary = HTMLHints.summary(of: #"<title>Librus Rodzina</title><script>location.href="/OAuth/Authorization/Grant?code=SECRET"</script>"#, baseURL: base)
        XCTAssertTrue(summary.contains("tytuł: „Librus Rodzina”"))
        XCTAssertTrue(summary.contains("dalej GET api.librus.pl/OAuth/Authorization/Grant"))
        XCTAssertFalse(summary.contains("SECRET"))
    }

}

extension LibrusClientFlowTests {
    func testFetchSchoolData() async throws {
        let librus = client()
        _ = try await librus.fetchLessons(weekStarts: [monday])
        let data = await librus.fetchSchoolData()
        XCTAssertTrue(data.eventsAvailable)
        XCTAssertEqual(data.events.map(\.id), ["77", "78"])
        XCTAssertEqual(data.events[0].kind, .test)
        XCTAssertEqual(data.events[0].subject, "Matematyka")
        XCTAssertEqual(data.events[0].lessonNo, 3)
        XCTAssertEqual(data.events[1].kind, .quiz)
        XCTAssertEqual(data.notices.first?.content, "Apel o 9:00")
        XCTAssertTrue(data.messagesAvailable)
        XCTAssertEqual(data.messages.first?.sender, "Anna Nowak")
        XCTAssertEqual(data.messages.first?.preview, "Proszę o zgody.")
        XCTAssertEqual(data.messages.first?.isRead, false)
        XCTAssertEqual(data.unreadMessages, 4)
        // Wiadomości: najpierw wejście przez Synergię.
        let paths = FakeLibrus.log.map { ($0.url.host ?? "") + $0.url.path }
        let initIndex = try XCTUnwrap(paths.firstIndex(of: "synergia.librus.pl/wiadomosci3"))
        let listIndex = try XCTUnwrap(paths.firstIndex(of: "wiadomosci.librus.pl/api/inbox/messages"))
        XCTAssertLessThan(initIndex, listIndex)
    }

    func testMessagesFailureDoesNotBreakAgenda() async throws {
        FakeLibrus.messagesStatus = 401
        let librus = client()
        _ = try await librus.fetchLessons(weekStarts: [monday])
        let data = await librus.fetchSchoolData()
        XCTAssertFalse(data.messagesAvailable)
        XCTAssertEqual(data.inboxIssue, .session)
        XCTAssertEqual(FakeLibrus.log.filter { $0.url.path == "/wiadomosci3" }.count, 2)
        XCTAssertEqual(data.events.count, 2)
    }
    func testInboxReopensAfterRenewingSynergiaSession() async throws {
        FakeLibrus.messagesRequireSessionRenewal = true
        let librus = client()
        _ = try await librus.fetchLessons(weekStarts: [monday])
        let data = await librus.fetchSchoolData()
        XCTAssertTrue(data.messagesAvailable)
        XCTAssertEqual(data.messages.map(\.id), ["m9"])
        XCTAssertNil(data.inboxIssue)
        let requests = FakeLibrus.log.map { $0.url.path }
        let first = try XCTUnwrap(requests.firstIndex(of: "/api/inbox/messages"))
        let renewal = try XCTUnwrap(requests.firstIndex(of: "/refreshToken"))
        let second = try XCTUnwrap(requests.lastIndex(of: "/api/inbox/messages"))
        XCTAssertLessThan(first, renewal)
        XCTAssertLessThan(renewal, second)
    }

    func testInboxFollowsRedirectThroughLibrusPortal() async throws {
        FakeLibrus.messagesUsePortalRedirect = true
        let librus = client()
        _ = try await librus.fetchLessons(weekStarts: [monday])
        let data = await librus.fetchSchoolData()
        XCTAssertTrue(data.messagesAvailable)
        let paths = FakeLibrus.log.map { $0.url.path }
        let portal = try XCTUnwrap(paths.firstIndex(of: "/portal-poczty"))
        let inbox = try XCTUnwrap(paths.firstIndex(of: "/nowy/inbox"))
        let list = try XCTUnwrap(paths.firstIndex(of: "/api/inbox/messages"))
        XCTAssertLessThan(portal, inbox)
        XCTAssertLessThan(inbox, list)
    }

    func testInboxRedirectIsLimitedToLibrusHTTPS() throws {
        for address in ["https://portal.librus.pl/a", "https://librus.pl/a"] {
            let url = try XCTUnwrap(URL(string: address))
            XCTAssertEqual(LibrusClient.secureInboxRedirect(url), url)
        }
        let http = try XCTUnwrap(URL(string: "http://portal.librus.pl:80/a?x=1"))
        XCTAssertEqual(LibrusClient.secureInboxRedirect(http)?.absoluteString, "https://portal.librus.pl/a?x=1")
        for address in ["https://librus.pl.example.org/a", "https://portal.librus.pl:8080/a", "ftp://portal.librus.pl/a"] {
            XCTAssertNil(LibrusClient.secureInboxRedirect(try XCTUnwrap(URL(string: address))))
        }
    }

    func testUnavailableSectionsKeepTheirDataButSuccessfulEmptySectionClearsIt() async throws {
        let librus = client()
        _ = try await librus.fetchLessons(weekStarts: [monday])
        let first = await librus.fetchSchoolData()
        FakeLibrus.noticesStatus = 500
        FakeLibrus.messagesStatus = 500
        let response = await librus.fetchSchoolData()
        let cached = response.retainingUnavailableSections(from: first)
        XCTAssertTrue(cached.eventsAvailable)
        XCTAssertEqual(cached.noticesAvailable, false)
        XCTAssertFalse(cached.messagesAvailable)
        XCTAssertEqual(cached.notices, first.notices)
        XCTAssertEqual(cached.messages, first.messages)
        XCTAssertEqual(cached.unreadMessages, first.unreadMessages)
        let cleared = SchoolData(noticesAvailable: true).retainingUnavailableSections(from: cached)
        XCTAssertTrue(cleared.notices.isEmpty)
        XCTAssertTrue(cleared.messages.isEmpty)
        XCTAssertNil(cleared.unreadMessages)
    }

    func testInboxDenialStopsBeforeTryingToReadMessages() async throws {
        FakeLibrus.messagesInitStatus = 403
        let librus = client()
        _ = try await librus.fetchLessons(weekStarts: [monday])
        let data = await librus.fetchSchoolData()
        XCTAssertFalse(data.messagesAvailable)
        XCTAssertEqual(data.inboxIssue, .unavailable)
        XCTAssertTrue(data.eventsAvailable)
        XCTAssertFalse(FakeLibrus.log.contains { $0.url.path == "/api/inbox/messages" })
    }

}
