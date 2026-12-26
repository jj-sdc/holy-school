import Foundation
import SwiftUI
import UserNotifications

struct SchoolEventDTO: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let createdAt: String?
    let eventType: String
    let title: String
    let body: String?
    let targetDate: String?
    let targetClass: String?
    let subjectName: String?
    let newRoom: String?
    let isActive: Bool?

    enum CodingKeys: String, CodingKey {
        case id
        case createdAt = "created_at"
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

private struct SchoolCabinetRowDTO: Codable {
    let className: String
    let rooms: [String: String]

    enum CodingKeys: String, CodingKey {
        case className = "class_name"
        case rooms
    }
}

@MainActor
final class NotificationManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    @Published var activeUAVAlert: SchoolEventDTO?
    @Published var cloudLessonEvents: [SchoolEventDTO] = []

    private let center = UNUserNotificationCenter.current()
    private let lastEventIdKey = "holy_diary_last_cloud_event_id"

    private override init() {
        super.init()
    }

    func configure() {
        center.delegate = self
        requestPermission()
    }

    func requestPermission() {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    // MARK: - Marks & Official Cancellations Diff

    func processSnapshotDiff(
        old: DiarySnapshot?,
        new: DiarySnapshot,
        store: LocalUserStore
    ) {
        guard let old else { return }
        let hideDetails = BiometricAuthManager.shared.isEnabled || store.isPasscodeEnabled

        if store.notifyNewMarks {
            let oldIds = Set(old.marks.map(\.stableId))
            let added = new.marks.filter { !oldIds.contains($0.stableId) }

            for mark in added.prefix(5) {
                if hideDetails {
                    sendLocal(
                        id: "mark_\(mark.stableId)",
                        title: "holy diary",
                        body: "Появилась новая оценка — открой дневник"
                    )
                    continue
                }

                let subject = mark.subjectName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Предмет"
                let val = mark.markValue1?.value ?? "?"
                let work = mark.workTypeDescription ?? mark.comment ?? ""

                let title = mark.numericValue == 2
                    ? "Прилетела \(val) по \(subject)"
                    : "Новая оценка: \(val) · \(subject)"
                let body = mark.numericValue == 2
                    ? (work.isEmpty ? "Крепись..." : "\(work) · крепись...")
                    : (work.isEmpty ? "Новая отметка в дневнике" : work)

                sendLocal(id: "mark_\(mark.stableId)", title: title, body: body)
            }
        }

        if store.notifyCancellations {
            let oldCancelled = Set(old.lessons.filter(\.isCancelled).map(\.stableId))
            let todayStart = MySchoolDateHelper.startOfDay(Date())

            let newlyCancelled = new.lessons.filter { lesson in
                guard lesson.isCancelled, !oldCancelled.contains(lesson.stableId) else { return false }
                if let date = MySchoolDateHelper.parseDate(lesson.startDatetime) {
                    return date >= todayStart
                }
                return true
            }

            for lesson in newlyCancelled.prefix(4) {
                let subject = lesson.subjectName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Урок"
                let dateStr = lesson.startDatetime.map { String($0.prefix(10)) } ?? ""
                sendLocal(
                    id: "cancel_\(lesson.stableId)",
                    title: "Отменили урок: \(subject)",
                    body: dateStr.isEmpty ? "Можно чиллить" : "Дата: \(dateStr)"
                )
            }
        }
    }

    // MARK: - Supabase Cloud Sync (Events + Cabinets)

    @discardableResult
    func syncCloudEvents(store: LocalUserStore, manualCheck: Bool = false) async -> String {
        let baseURL = store.supabaseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let apiKey = store.supabaseAnonKey.trimmingCharacters(in: .whitespacesAndNewlines)

        AppLogger.shared.log(
            "CLOUD",
            "Sync start · class=\(store.effectiveClassName) · is65=\(store.isKrasnodarSchool65) · urlEmpty=\(baseURL.isEmpty) · keyEmpty=\(apiKey.isEmpty)"
        )

        guard !baseURL.isEmpty, !apiKey.isEmpty else {
            AppLogger.shared.log("CLOUD", "Aborted: empty URL or AnonKey")
            return "Укажи URL и ключ Supabase"
        }

        guard baseURL.lowercased().hasPrefix("https://"),
              let eventsURL = URL(string: "\(baseURL)/rest/v1/school_events?is_active=eq.true&order=id.desc&limit=40") else {
            AppLogger.shared.log("CLOUD", "Aborted: invalid URL \(baseURL)")
            return "URL Supabase должен начинаться с https://"
        }

        let cabCount = await syncCabinets(baseURL: baseURL, apiKey: apiKey, store: store)

        var req = URLRequest(url: eventsURL)
        req.timeoutInterval = 12
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        if apiKey.hasPrefix("eyJ") {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                AppLogger.shared.log("CLOUD", "Events: empty HTTP response")
                return "Нет ответа от Supabase"
            }
            guard (200...299).contains(http.statusCode) else {
                let raw = String(data: data, encoding: .utf8) ?? ""
                AppLogger.shared.log("CLOUD", "Events HTTP \(http.statusCode): \(raw.prefix(200))")
                return "Ошибка Supabase: HTTP \(http.statusCode)"
            }

            let allEvents = try JSONDecoder().decode([SchoolEventDTO].self, from: data)
            let myClass = store.effectiveClassName

            if let latestUAV = allEvents.first(where: { $0.eventType == "uav_alert" || $0.eventType == "uav_clear" }) {
                activeUAVAlert = (latestUAV.eventType == "uav_alert") ? latestUAV : nil
            } else {
                activeUAVAlert = nil
            }

            let relevantEvents = allEvents.filter { ev in
                let tc = (ev.targetClass ?? "ALL").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if tc.isEmpty || tc == "ALL" { return true }
                return !myClass.isEmpty && tc == myClass
            }

            cloudLessonEvents = relevantEvents.filter {
                $0.eventType == "lesson_cancel" ||
                $0.eventType == "lesson_replace" ||
                $0.eventType == "room_change"
            }

            AppLogger.shared.log(
                "CLOUD",
                "Events HTTP 200 · total=\(allEvents.count) · for[\(myClass)]=\(cloudLessonEvents.count) · cabinetsClasses=\(cabCount)"
            )

            let lastSeenId = UserDefaults.standard.integer(forKey: lastEventIdKey)
            if let maxId = relevantEvents.map(\.id).max() {
                if maxId > lastSeenId {
                    let fresh = lastSeenId == 0
                        ? Array(relevantEvents.prefix(1))
                        : relevantEvents.filter { $0.id > lastSeenId }.sorted { $0.id < $1.id }
                    for ev in fresh {
                        notifyIfAllowed(event: ev, store: store)
                    }
                    UserDefaults.standard.set(maxId, forKey: lastEventIdKey)
                } else if manualCheck, let latest = relevantEvents.first {
                    notifyIfAllowed(event: latest, store: store)
                }
            }

            return "Связь ок · событий: \(relevantEvents.count) · классов каб.: \(cabCount)"
        } catch {
            AppLogger.shared.log("CLOUD", "Events error: \(error.localizedDescription)")
            return "Ошибка сети: \(error.localizedDescription)"
        }
    }

    private func syncCabinets(baseURL: String, apiKey: String, store: LocalUserStore) async -> Int {
        guard let url = URL(string: "\(baseURL)/rest/v1/school_cabinets?select=class_name,rooms") else {
            return 0
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue(apiKey, forHTTPHeaderField: "apikey")
        if apiKey.hasPrefix("eyJ") {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                AppLogger.shared.log("CABINETS", "Empty HTTP response")
                return 0
            }
            guard (200...299).contains(http.statusCode) else {
                let raw = String(data: data, encoding: .utf8) ?? ""
                AppLogger.shared.log("CABINETS", "HTTP \(http.statusCode): \(raw.prefix(200))")
                return 0
            }
            let rows = try JSONDecoder().decode([SchoolCabinetRowDTO].self, from: data)
            var map: [String: [String: String]] = [:]
            for row in rows {
                map[row.className.uppercased()] = row.rooms
            }
            store.updateCloudCabinets(map)
            AppLogger.shared.log("CABINETS", "Loaded \(rows.count) classes: \(map.keys.sorted().joined(separator: ", "))")
            return rows.count
        } catch {
            AppLogger.shared.log("CABINETS", "Decode/Net error: \(error.localizedDescription)")
            return 0
        }
    }

    func lessonEvent(for date: Date, subject: String) -> SchoolEventDTO? {
        let dayKey = MySchoolDateHelper.dayKey(for: date)
        let target = Self.normalizeSubject(subject)

        return cloudLessonEvents.first { ev in
            if let evDate = ev.targetDate, !evDate.isEmpty, evDate != dayKey {
                return false
            }
            guard let rawSubj = ev.subjectName, !rawSubj.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return false
            }
            let evSubj = Self.normalizeSubject(rawSubj)
            return target.contains(evSubj) || evSubj.contains(target)
        }
    }

    private static func normalizeSubject(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "ё", with: "е")
    }

    func sendTestNotification() {
        requestPermission()
        sendLocal(
            id: "test_\(UUID().uuidString)",
            title: "holy diary на связи",
            body: "Уведомления работают чётко"
        )
    }

    private func notifyIfAllowed(event: SchoolEventDTO, store: LocalUserStore) {
        switch event.eventType {
        case "uav_alert", "uav_clear":
            guard store.notifyUAV else { return }
            sendLocal(id: "cloud_\(event.id)", title: event.title, body: event.body ?? "")
        case "lesson_cancel", "lesson_replace", "room_change":
            guard store.notifyCancellations else { return }
            sendLocal(id: "cloud_\(event.id)", title: event.title, body: event.body ?? "")
        default:
            break
        }
    }

    private func sendLocal(id: String, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}

// MARK: - Red UAV Banner

struct UAVAlertBanner: View {
    let event: SchoolEventDTO
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.white)

            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                if let body = event.body, !body.isEmpty {
                    Text(body)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 4)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.bold())
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(6)
                    .background(Color.white.opacity(0.18), in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.red.gradient)
        )
        .shadow(color: Color.red.opacity(0.35), radius: 10, y: 4)
        .padding(.horizontal, 14)
        .padding(.top, 4)
    }
}

// MARK: - Notifications Settings View

struct NotificationsSettingsView: View {
    @ObservedObject var store: LocalUserStore
    @State private var syncStatus: String?
    @State private var isChecking = false

    var body: some View {
        List {
            Section("Уведомления") {
                Toggle("Новые оценки", isOn: Binding(
                    get: { store.notifyNewMarks },
                    set: {
                        store.notifyNewMarks = $0
                        if $0 { NotificationManager.shared.requestPermission() }
                    }
                ))

                Toggle("Отмены и замены уроков", isOn: Binding(
                    get: { store.notifyCancellations },
                    set: {
                        store.notifyCancellations = $0
                        if $0 { NotificationManager.shared.requestPermission() }
                    }
                ))

                Toggle("Беспилотная опасность (БПЛА)", isOn: Binding(
                    get: { store.notifyUAV },
                    set: {
                        store.notifyUAV = $0
                        if $0 { NotificationManager.shared.requestPermission() }
                    }
                ))
            }

            Section(
                header: Text("Облако Supabase"),
                footer: Text(
                    store.isUsingDefaultSchool65Cloud
                        ? "Активен встроенный пресет школы №65 (Краснодар). Свой ключ вводить не нужно."
                        : "Project URL (строго https://) и публичный Anon Key. Ключ хранится в Keychain."
                )
            ) {
                TextField("https://xxxxx.supabase.co", text: Binding(
                    get: { store.supabaseURL },
                    set: { store.supabaseURL = $0 }
                ))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                SecureField("Anon / Publishable Key", text: Binding(
                    get: { store.supabaseAnonKey },
                    set: { store.supabaseAnonKey = $0 }
                ))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                Button {
                    guard !isChecking else { return }
                    isChecking = true
                    Task {
                        syncStatus = await NotificationManager.shared.syncCloudEvents(store: store, manualCheck: true)
                        isChecking = false
                    }
                } label: {
                    HStack {
                        Text("Проверить связь и загрузить кабинеты")
                        Spacer()
                        if isChecking { ProgressView() }
                    }
                }

                if let syncStatus {
                    Text(syncStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button("Тестовое уведомление") {
                    NotificationManager.shared.sendTestNotification()
                }
            }
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, 100, for: .scrollContent)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Уведомления")
        .navigationBarTitleDisplayMode(.inline)
    }
}