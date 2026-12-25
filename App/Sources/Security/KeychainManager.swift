import CryptoKit
import Foundation
import Security

enum KeychainKey: String, CaseIterable {
    case cookiesData = "holydiary.cookies"
    case gosuslugiLogin = "holydiary.gosuslugi.login"
    case gosuslugiPassword = "holydiary.gosuslugi.password"
    case totpSecret = "holydiary.gosuslugi.totp_secret"
    case studentId = "holydiary.student_id"

    // Security & Lock
    case passcodeHash = "holydiary.pin.hash"
    case passcodeSalt = "holydiary.pin.salt"
    case passcodeFailCount = "holydiary.pin.fail_count"
    case passcodeLockoutUntil = "holydiary.pin.lockout_until"
    case faceIDEnabled = "holydiary.faceid.enabled"
    case cacheEncryptionKey = "holydiary.cache.aes_key"

    // Supabase & Admin
    case supabaseAnonKey = "holydiary.supabase.anon_key"
    case supabaseAdminAccessToken = "holydiary.supabase.admin_access"
    case supabaseAdminRefreshToken = "holydiary.supabase.admin_refresh"
    case supabaseAdminEmail = "holydiary.supabase.admin_email"

    // Diary Provider & MESH
    case diaryProvider = "holydiary.provider"
    case meshToken = "holydiary.mesh.token"
    case meshProfileId = "holydiary.mesh.profile_id"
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

final class KeychainManager: @unchecked Sendable {
    static let shared = KeychainManager()

    private let service = "com.jjsdc.holydiary"
    private let lock = NSLock()

    private init() {}

    // MARK: - Raw Data

    func saveData(_ data: Data, for key: KeychainKey) throws {
        lock.lock()
        defer { lock.unlock() }
        try saveDataUnlocked(data, for: key)
    }

    func loadData(for key: KeychainKey) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return loadDataUnlocked(for: key)
    }

    func delete(_ key: KeychainKey) {
        lock.lock()
        defer { lock.unlock() }
        deleteUnlocked(key)
    }

    // MARK: - Typed Helpers

    func saveString(_ value: String, for key: KeychainKey) throws {
        guard let data = value.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }
        try saveData(data, for: key)
    }

    func loadString(for key: KeychainKey) -> String? {
        guard let data = loadData(for: key) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func saveBool(_ value: Bool, for key: KeychainKey) {
        try? saveString(value ? "1" : "0", for: key)
    }

    func loadBool(for key: KeychainKey) -> Bool? {
        guard let raw = loadString(for: key) else { return nil }
        return raw == "1"
    }

    func saveInt(_ value: Int, for key: KeychainKey) {
        try? saveString(String(value), for: key)
    }

    func loadInt(for key: KeychainKey) -> Int? {
        guard let raw = loadString(for: key) else { return nil }
        return Int(raw)
    }

    func saveDouble(_ value: Double, for key: KeychainKey) {
        try? saveString(String(value), for: key)
    }

    func loadDouble(for key: KeychainKey) -> Double? {
        guard let raw = loadString(for: key) else { return nil }
        return Double(raw)
    }

    func getOrCreateSymmetricKey(for key: KeychainKey = .cacheEncryptionKey) -> SymmetricKey {
        lock.lock()
        defer { lock.unlock() }

        if let existing = loadDataUnlocked(for: key), existing.count == 32 {
            return SymmetricKey(data: existing)
        }
        let fresh = SymmetricKey(size: .bits256)
        let rawData = fresh.withUnsafeBytes { Data($0) }
        try? saveDataUnlocked(rawData, for: key)
        return fresh
    }

    // MARK: - Cookies (Thread-Safe)

    func saveCookies(_ cookies: [HTTPCookie]) throws {
        lock.lock()
        defer { lock.unlock() }

        let filtered = cookies.filter { Self.isAllowedCookieDomain($0.domain) }
        let stored = filtered.map(StoredCookie.init)
        let data = try JSONEncoder().encode(stored)
        try saveDataUnlocked(data, for: .cookiesData)
    }

    func loadCookies() -> [HTTPCookie] {
        lock.lock()
        defer { lock.unlock() }
        return loadCookiesUnlocked()
    }

    func mergeCookies(_ incoming: [HTTPCookie]) {
        let validIncoming = incoming.filter { Self.isAllowedCookieDomain($0.domain) }
        guard !validIncoming.isEmpty else { return }

        lock.lock()
        defer { lock.unlock() }

        var existing = loadCookiesUnlocked()
        for newCookie in validIncoming {
            existing.removeAll {
                $0.name == newCookie.name &&
                $0.domain.lowercased() == newCookie.domain.lowercased() &&
                $0.path == newCookie.path
            }
            if !newCookie.value.isEmpty {
                existing.append(newCookie)
            }
        }
        let stored = existing.map(StoredCookie.init)
        if let data = try? JSONEncoder().encode(stored) {
            try? saveDataUnlocked(data, for: .cookiesData)
        }
    }

    func hasActiveSessionCookie() -> Bool {
        if loadString(for: .diaryProvider) == "mesh" {
            return !(loadString(for: .meshToken) ?? "").isEmpty
        }
        let now = Date()
        return loadCookies().contains { cookie in
            guard cookie.name == "acc_t", !cookie.value.isEmpty else { return false }
            if let exp = cookie.expiresDate, exp < now { return false }
            return true
        }
    }

    func clearSession() {
        delete(.cookiesData)
        delete(.studentId)
        delete(.meshToken)
        delete(.meshProfileId)
        delete(.diaryProvider)
    }

    func clearAutoLogin() {
        delete(.gosuslugiLogin)
        delete(.gosuslugiPassword)
        delete(.totpSecret)
    }

    func clearAdminSession() {
        delete(.supabaseAdminAccessToken)
        delete(.supabaseAdminRefreshToken)
        delete(.supabaseAdminEmail)
    }

    func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        KeychainKey.allCases.forEach { deleteUnlocked($0) }
    }

    // MARK: - Private Unlocked Ops

    private func saveDataUnlocked(_ data: Data, for key: KeychainKey) throws {
        deleteUnlocked(key)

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

    private func loadDataUnlocked(for key: KeychainKey) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { return nil }
        return item as? Data
    }

    private func deleteUnlocked(_ key: KeychainKey) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue
        ]
        SecItemDelete(query as CFDictionary)
    }

    private func loadCookiesUnlocked() -> [HTTPCookie] {
        guard let data = loadDataUnlocked(for: .cookiesData),
              let stored = try? JSONDecoder().decode([StoredCookie].self, from: data) else {
            return []
        }
        return stored.compactMap { $0.toHTTPCookie() }
    }

    private static func isAllowedCookieDomain(_ rawDomain: String) -> Bool {
        let domain = rawDomain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let allowedRoots = ["gosuslugi.ru", "gu-st.ru", "mos.ru"]
        return allowedRoots.contains { root in
            domain == root || domain.hasSuffix(".\(root)")
        }
    }
}