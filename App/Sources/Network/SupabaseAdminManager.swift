import Foundation

private struct SupabaseAuthResponse: Decodable {
    let accessToken: String
    let refreshToken: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
    }
}

private struct NewSchoolEventBody: Encodable {
    let eventType: String
    let title: String
    let body: String?
    let targetDate: String?
    let targetClass: String
    let subjectName: String?
    let newRoom: String?
    let isActive: Bool

    enum CodingKeys: String, CodingKey {
        case eventType = "event_type"
        case title
        case body
        case targetDate = "target_date"
        case targetClass = "target_class"
        case subjectName = "subject_name"
        case newRoom = "new_room"
        case isActive = "is_active"
    }
}

@MainActor
final class SupabaseAdminManager: ObservableObject {
    static let shared = SupabaseAdminManager()

    @Published var isSignedIn: Bool = false
    @Published var adminEmail: String = ""
    @Published var allActiveEvents: [SchoolEventDTO] = []
    @Published var isBusy: Bool = false
    @Published var statusText: String?

    private init() {
        if let token = KeychainManager.shared.loadString(for: .supabaseAdminAccessToken), !token.isEmpty {
            isSignedIn = true
            adminEmail = KeychainManager.shared.loadString(for: .supabaseAdminEmail) ?? ""
        }
    }

    func signIn(email: String, password: String, store: LocalUserStore) async -> Bool {
        let baseURL = normalizedBaseURL(store: store)
        let apiKey = store.supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !baseURL.isEmpty, !apiKey.isEmpty else {
            statusText = "Нет URL или Anon Key Supabase"
            AppLogger.shared.log("ADMIN", "SignIn aborted: empty url/key")
            return false
        }
        guard let url = URL(string: "\(baseURL)/auth/v1/token?grant_type=password") else {
            statusText = "Кривой URL Supabase"
            return false
        }

        isBusy = true
        defer { isBusy = false }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password
        ])

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                statusText = "Пустой ответ сервера"
                return false
            }
            guard (200...299).contains(http.statusCode) else {
                let raw = String(data: data, encoding: .utf8) ?? ""
                AppLogger.shared.log("ADMIN", "SignIn HTTP \(http.statusCode): \(raw.prefix(200))")
                statusText = "Ошибка входа (HTTP \(http.statusCode))"
                return false
            }
            let auth = try JSONDecoder().decode(SupabaseAuthResponse.self, from: data)
            try? KeychainManager.shared.saveString(auth.accessToken, for: .supabaseAdminAccessToken)
            if let refresh = auth.refreshToken {
                try? KeychainManager.shared.saveString(refresh, for: .supabaseAdminRefreshToken)
            }
            try? KeychainManager.shared.saveString(email, for: .supabaseAdminEmail)
            isSignedIn = true
            adminEmail = email
            statusText = "Вход выполнен"
            AppLogger.shared.log("ADMIN", "SignIn OK as \(email)")
            await loadAllActiveEvents(store: store)
            return true
        } catch {
            AppLogger.shared.log("ADMIN", "SignIn error: \(error.localizedDescription)")
            statusText = "Ошибка сети: \(error.localizedDescription)"
            return false
        }
    }

    func signOut() {
        KeychainManager.shared.clearAdminSession()
        isSignedIn = false
        adminEmail = ""
        allActiveEvents = []
        statusText = nil
        AppLogger.shared.log("ADMIN", "Signed out")
    }

    private func refreshAccessToken(store: LocalUserStore) async -> String? {
        let baseURL = normalizedBaseURL(store: store)
        let apiKey = store.supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let refreshToken = KeychainManager.shared.loadString(for: .supabaseAdminRefreshToken),
              !refreshToken.isEmpty,
              !baseURL.isEmpty, !apiKey.isEmpty,
              let url = URL(string: "\(baseURL)/auth/v1/token?grant_type=refresh_token") else {
            AppLogger.shared.log("ADMIN", "Token refresh skipped: no refresh token")
            return nil
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["refresh_token": refreshToken])

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                AppLogger.shared.log("ADMIN", "Token refresh failed HTTP \(code)")
                return nil
            }
            let auth = try JSONDecoder().decode(SupabaseAuthResponse.self, from: data)
            try? KeychainManager.shared.saveString(auth.accessToken, for: .supabaseAdminAccessToken)
            if let newRefresh = auth.refreshToken {
                try? KeychainManager.shared.saveString(newRefresh, for: .supabaseAdminRefreshToken)
            }
            AppLogger.shared.log("ADMIN", "Token refreshed OK")
            return auth.accessToken
        } catch {
            AppLogger.shared.log("ADMIN", "Token refresh error: \(error.localizedDescription)")
            return nil
        }
    }

    private func performAuthedRequest(_ req: URLRequest, store: LocalUserStore) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        if http.statusCode == 401, let newToken = await refreshAccessToken(store: store) {
            var retry = req
            retry.setValue("Bearer \(newToken)", forHTTPHeaderField: "Authorization")
            let (retryData, retryResp) = try await URLSession.shared.data(for: retry)
            guard let retryHttp = retryResp as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            return (retryData, retryHttp)
        }
        return (data, http)
    }

    func loadAllActiveEvents(store: LocalUserStore) async {
        let baseURL = normalizedBaseURL(store: store)
        let apiKey = store.supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !baseURL.isEmpty, !apiKey.isEmpty,
              let url = URL(string: "\(baseURL)/rest/v1/school_events?is_active=eq.true&order=id.desc&limit=50") else {
            AppLogger.shared.log("ADMIN", "LoadEvents aborted: empty url/key")
            return
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        if let token = KeychainManager.shared.loadString(for: .supabaseAdminAccessToken) {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        do {
            let (data, http) = try await performAuthedRequest(req, store: store)
            guard (200...299).contains(http.statusCode) else {
                let raw = String(data: data, encoding: .utf8) ?? ""
                AppLogger.shared.log("ADMIN", "LoadEvents HTTP \(http.statusCode): \(raw.prefix(200))")
                return
            }
            let decoded = try JSONDecoder().decode([SchoolEventDTO].self, from: data)
            allActiveEvents = decoded
            AppLogger.shared.log("ADMIN", "Loaded \(decoded.count) active events")
        } catch {
            AppLogger.shared.log("ADMIN", "LoadEvents error: \(error.localizedDescription)")
        }
    }

    func publishEvent(
        eventType: String,
        title: String,
        body: String?,
        targetDate: Date?,
        targetClass: String,
        subjectName: String?,
        newRoom: String?,
        store: LocalUserStore
    ) async -> Bool {
        let baseURL = normalizedBaseURL(store: store)
        let apiKey = store.supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let token = KeychainManager.shared.loadString(for: .supabaseAdminAccessToken),
              !baseURL.isEmpty, !apiKey.isEmpty,
              let url = URL(string: "\(baseURL)/rest/v1/school_events") else {
            statusText = "Нужно войти в админку"
            AppLogger.shared.log("ADMIN", "Publish aborted: missing token/url/key")
            return false
        }

        isBusy = true
        defer { isBusy = false }

        let dateKey = targetDate.map { MySchoolDateHelper.dayKey(for: $0) }
        let payload = NewSchoolEventBody(
            eventType: eventType,
            title: title,
            body: body?.isEmpty == true ? nil : body,
            targetDate: dateKey,
            targetClass: targetClass.uppercased(),
            subjectName: subjectName?.isEmpty == true ? nil : subjectName,
            newRoom: newRoom?.isEmpty == true ? nil : newRoom,
            isActive: true
        )

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("return=representation", forHTTPHeaderField: "Prefer")
        req.httpBody = try? JSONEncoder().encode(payload)

        do {
            let (data, http) = try await performAuthedRequest(req, store: store)
            guard (200...299).contains(http.statusCode) else {
                let raw = String(data: data, encoding: .utf8) ?? ""
                AppLogger.shared.log("ADMIN", "Publish HTTP \(http.statusCode): \(raw.prefix(250))")
                statusText = "HTTP \(http.statusCode): \(raw.prefix(120))"
                return false
            }
            AppLogger.shared.log("ADMIN", "Published OK: \(eventType) · \(targetClass) · \(subjectName ?? "") · \(dateKey ?? "")")
            statusText = "Опубликовано!"
            await loadAllActiveEvents(store: store)
            await NotificationManager.shared.syncCloudEvents(store: store)
            return true
        } catch {
            AppLogger.shared.log("ADMIN", "Publish error: \(error.localizedDescription)")
            statusText = "Ошибка сети: \(error.localizedDescription)"
            return false
        }
    }

    func deactivateEvent(id: Int, store: LocalUserStore) async {
        let baseURL = normalizedBaseURL(store: store)
        let apiKey = store.supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let token = KeychainManager.shared.loadString(for: .supabaseAdminAccessToken),
              !baseURL.isEmpty, !apiKey.isEmpty,
              let url = URL(string: "\(baseURL)/rest/v1/school_events?id=eq.\(id)") else {
            return
        }

        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.timeoutInterval = 12
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["is_active": false])

        do {
            let (data, http) = try await performAuthedRequest(req, store: store)
            if (200...299).contains(http.statusCode) {
                AppLogger.shared.log("ADMIN", "Deactivated event #\(id)")
            } else {
                let raw = String(data: data, encoding: .utf8) ?? ""
                AppLogger.shared.log("ADMIN", "Deactivate #\(id) HTTP \(http.statusCode): \(raw.prefix(200))")
            }
        } catch {
            AppLogger.shared.log("ADMIN", "Deactivate #\(id) error: \(error.localizedDescription)")
        }

        await loadAllActiveEvents(store: store)
        await NotificationManager.shared.syncCloudEvents(store: store)
    }

    private func normalizedBaseURL(store: LocalUserStore) -> String {
        let raw = store.supabaseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return raw.lowercased().hasPrefix("https://") ? raw : ""
    }
}