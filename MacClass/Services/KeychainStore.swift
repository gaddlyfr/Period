import Foundation
import Security

/// Login i hasło do Librusa w Pęku kluczy (nigdy w plikach ani UserDefaults).
struct KeychainStore: Sendable {
    let service: String

    init(service: String = "com.local.macclass.librus") {
        self.service = service
    }

    enum KeychainError: LocalizedError {
        case status(OSStatus)

        var errorDescription: String? {
            switch self {
            case let .status(code):
                let message = SecCopyErrorMessageString(code, nil) as String? ?? "\(code)"
                return String(localized: "Pęk kluczy: \(message)")
            }
        }
    }

    func save(_ credentials: LibrusCredentials) throws {
        delete()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: credentials.login,
            kSecAttrLabel as String: "MacClass — Librus",
            kSecValueData as String: Data(credentials.password.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError.status(status) }
    }

    func load() -> LibrusCredentials? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let item = result as? [String: Any],
              let login = item[kSecAttrAccount as String] as? String,
              let data = item[kSecValueData as String] as? Data else { return nil }
        return LibrusCredentials(login: login, password: String(decoding: data, as: UTF8.self))
    }

    /// Sam login (atrybut wpisu) — bez odczytu hasła, więc bez okna zgody Pęku kluczy.
    func storedLogin() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let item = result as? [String: Any] else { return nil }
        return item[kSecAttrAccount as String] as? String
    }

    func delete() {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(query as CFDictionary)
    }
}

/// Dane logowania w pamięci na czas działania aplikacji (bez zapisu na dysk).
final class CredentialsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: LibrusCredentials?

    var value: LibrusCredentials? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
