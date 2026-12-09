import Foundation

/// Analiza stron HTML z procesu logowania: przekierowania wykonywane przez przeglądarkę
/// (meta refresh, JavaScript, automatycznie wysyłany formularz) i bezpieczne podsumowanie do diagnostyki.
enum HTMLHints {
    /// Następny krok, który wykonałaby przeglądarka.
    enum NextStep: Equatable {
        case get(URL)
        case post(URL, fields: [String: String])
    }

    static func nextStep(in html: String, baseURL: URL) -> NextStep? {
        // 1. <meta http-equiv="refresh" content="0; url=…">
        if let target = firstMatch(#"<meta[^>]+http-equiv\s*=\s*["']?refresh["']?[^>]*content\s*=\s*["'][^"']*url\s*=\s*([^"'>\s]+)"#, in: html),
           let url = resolve(target, baseURL) {
            return .get(url)
        }
        // 2. window.location / location.href / location.replace / location.assign
        let scriptPatterns = [
            #"(?:window\.|document\.|top\.)?location(?:\.href)?\s*=\s*["']([^"']+)["']"#,
            #"location\.(?:replace|assign)\(\s*["']([^"']+)["']\s*\)"#,
        ]
        for pattern in scriptPatterns {
            if let target = firstMatch(pattern, in: html), let url = resolve(target, baseURL) {
                return .get(url)
            }
        }
        // 3. Formularz (zwykle wysyłany automatycznie skryptem) — tylko gdy nie ma pól do wpisania przez człowieka.
        if let form = firstMatch(#"(<form[\s\S]*?</form>)"#, in: html) {
            let visibleInputs = matches(#"<input(?![^>]*type\s*=\s*["']?(?:hidden|submit)["']?)[^>]*>"#, in: form)
            guard visibleInputs.isEmpty else { return nil } // np. pole na kod 2FA
            let action = firstMatch(#"<form[^>]*action\s*=\s*["']([^"']*)["']"#, in: form) ?? baseURL.absoluteString
            let method = (firstMatch(#"<form[^>]*method\s*=\s*["']?(\w+)"#, in: form) ?? "get").lowercased()
            guard let url = resolve(action.isEmpty ? baseURL.absoluteString : action, baseURL) else { return nil }
            var fields: [String: String] = [:]
            for input in matches(#"<input[^>]*>"#, in: form) {
                if let name = firstMatch(#"name\s*=\s*["']([^"']*)["']"#, in: input) {
                    fields[decodeEntities(name)] = decodeEntities(firstMatch(#"value\s*=\s*["']([^"']*)["']"#, in: input) ?? "")
                }
            }
            return method == "post" ? .post(url, fields: fields) : .get(url)
        }
        return nil
    }

    /// Podsumowanie strony bez danych osobowych: tytuł (skrócony), docelowe ścieżki (bez parametrów), słowa kluczowe.
    static func summary(of html: String, baseURL: URL) -> String {
        var parts: [String] = ["\(html.utf8.count) B"]
        if let title = firstMatch(#"<title[^>]*>([\s\S]*?)</title>"#, in: html)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            parts.append("tytuł: „\(String(title.prefix(60)))”")
        }
        switch nextStep(in: html, baseURL: baseURL) {
        case let .get(url): parts.append("dalej GET \(url.host ?? "")\(url.path)")
        case let .post(url, fields): parts.append("dalej POST \(url.host ?? "")\(url.path) pola: \(fields.keys.sorted().joined(separator: ","))")
        case nil: parts.append("brak przekierowania")
        }
        let lower = html.lowercased()
        let keywords = ["captcha", "2fa", "kod", "weryfikac", "javascript", "cookie", "błąd", "error", "blok", "fortiweb", "challenge"]
            .filter { lower.contains($0) }
        if !keywords.isEmpty { parts.append("zawiera: " + keywords.joined(separator: ",")) }
        return parts.joined(separator: "; ")
    }

    // MARK: Pomocnicze

    private static func resolve(_ target: String, _ base: URL) -> URL? {
        let cleaned = decodeEntities(target.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !cleaned.isEmpty, !cleaned.hasPrefix("#"), !cleaned.lowercased().hasPrefix("javascript:") else { return nil }
        guard let url = URL(string: cleaned, relativeTo: base)?.absoluteURL,
              let host = url.host, host.hasSuffix("librus.pl") else { return nil } // nigdy poza Librusa
        return url
    }

    private static func decodeEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "\\/", with: "/")
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }
}
