import Foundation
import Security

enum KeychainKey: String, CaseIterable {
    case cookiesData = "holydiary.cookies"
    case gosuslugiLogin = "holydiary.gosuslugi.login"
    case gosuslugiPassword = "holydiary.gosuslugi.password"
    case totpSecret = "holydiary.gosuslugi.totp_secret"
    case studentId = "holydiary.student_id"
}

enum KeychainError: LocalizedError {
    case encodingFailed
    case unhandledError(status: OSStatus)

    var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return "Не удалось закодировать данные для Keychain"
        case .unhandledError(let status):
            return "Ошибка Keychain (код \(status))"
        }
    }
}

private struct StoredCookie: Codable {
    let name: String
    let value: String
    let domain: String
    let path: String
    let expiresDate: Date?
    let isSecure: Bool
    let isHTTPOnly: Bool

    init(cookie: HTTPCookie) {
        self.name = cookie.name
        self.value = cookie.value
        self.domain = cookie.domain
        self.path = cookie.path
        self.expiresDate = cookie.expiresDate
        self.isSecure = cookie.isSecure
        self.isHTTPOnly = cookie.isHTTPOnly
    }

    func toHTTPCookie() -> HTTPCookie? {
        var props: [HTTPCookiePropertyKey: Any] = [
            .name: name,
            .value: value,
            .domain: domain,
            .path: path
        ]
        if let expiresDate {
            props[.expires] = expiresDate
        }
        if isSecure {
            props[.secure] = "TRUE"
        }
        if isHTTPOnly {
            props[HTTPCookiePropertyKey("HttpOnly")] = "TRUE"
        }
        return HTTPCookie(properties: props)
    }
}

final class KeychainManager {
    static let shared = KeychainManager()

    private let service = "com.jjsdc.holydiary"

    private init() {}

    func saveData(_ data: Data, for key: KeychainKey) throws {
        delete(key)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: data
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unhandledError(status: status)
        }
    }

    func loadData(for key: KeychainKey) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else {
            return nil
        }
        return item as? Data
    }

    func saveString(_ value: String, for key: KeychainKey) throws {
        guard let data = value.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }
        try saveData(data, for: key)
    }

    func loadString(for key: KeychainKey) -> String? {
        guard let data = loadData(for: key) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    func delete(_ key: KeychainKey) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
        SecItemDelete(query as CFDictionary)
    }

    func saveCookies(_ cookies: [HTTPCookie]) throws {
        let stored = cookies.map(StoredCookie.init)
        let data = try JSONEncoder().encode(stored)
        try saveData(data, for: .cookiesData)
    }

    func loadCookies() -> [HTTPCookie] {
        guard let data = loadData(for: .cookiesData),
              let stored = try? JSONDecoder().decode([StoredCookie].self, from: data) else {
            return []
        }
        return stored.compactMap { $0.toHTTPCookie() }
    }

    func hasActiveSessionCookie() -> Bool {
        loadCookies().contains { $0.name == "acc_t" && !$0.value.isEmpty }
    }

    func clearSession() {
        delete(.cookiesData)
        delete(.studentId)
    }

    func clearAll() {
        KeychainKey.allCases.forEach { delete($0) }
    }
}