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
            statusText = "Сначала настрой URL и Anon Key Supabase в Уведомлениях"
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
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                statusText = "Неверный логин/пароль или нет доступа"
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
            await loadAllActiveEvents(store: store)
            return true
        } catch {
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
    }

    func loadAllActiveEvents(store: LocalUserStore) async {
        let baseURL = normalizedBaseURL(store: store)
        let apiKey = store.supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !baseURL.isEmpty, !apiKey.isEmpty,
              let url = URL(string: "\(baseURL)/rest/v1/school_events?is_active=eq.true&order=id.desc&limit=50") else {
            return
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        if let token = KeychainManager.shared.loadString(for: .supabaseAdminAccessToken) {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        if let (data, response) = try? await URLSession.shared.data(for: req),
           let http = response as? HTTPURLResponse,
           (200...299).contains(http.statusCode),
           let decoded = try? JSONDecoder().decode([SchoolEventDTO].self, from: data) {
            allActiveEvents = decoded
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
            return false
        }

        isBusy = true
        defer { isBusy = false }

        let payload = NewSchoolEventBody(
            eventType: eventType,
            title: title,
            body: body?.isEmpty == true ? nil : body,
            targetDate: targetDate.map { MySchoolDateHelper.dayKey(for: $0) },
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
        req.httpBody = try? JSONEncoder().encode(payload)

        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                statusText = "Нет прав (проверь RLS / admin_users)"
                return false
            }
            statusText = "Опубликовано!"
            await loadAllActiveEvents(store: store)
            await NotificationManager.shared.syncCloudEvents(store: store)
            return true
        } catch {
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

        _ = try? await URLSession.shared.data(for: req)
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