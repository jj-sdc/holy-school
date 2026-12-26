import CryptoKit
import Foundation
import SwiftUI
import UIKit

// MARK: - Bell Schedule Models

struct BellSlot: Codable, Identifiable, Hashable, Sendable {
    var id: UUID = UUID()
    var number: Int
    var startHour: Int
    var startMinute: Int
    var endHour: Int
    var endMinute: Int

    var startMinutesFromMidnight: Int { startHour * 60 + startMinute }
    var endMinutesFromMidnight: Int { endHour * 60 + endMinute }

    var timeRangeText: String {
        String(format: "%02d:%02d – %02d:%02d", startHour, startMinute, endHour, endMinute)
    }

    func startDate(on day: Date, calendar: Calendar = MySchoolDateHelper.calendar) -> Date? {
        var comps = calendar.dateComponents([.year, .month, .day], from: day)
        comps.hour = startHour
        comps.minute = startMinute
        comps.second = 0
        return calendar.date(from: comps)
    }

    func endDate(on day: Date, calendar: Calendar = MySchoolDateHelper.calendar) -> Date? {
        var comps = calendar.dateComponents([.year, .month, .day], from: day)
        comps.hour = endHour
        comps.minute = endMinute
        comps.second = 0
        return calendar.date(from: comps)
    }
}

struct BellPreset: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var slots: [BellSlot]

    static let standard = BellPreset(
        id: "standard",
        name: "1 смена (обычные)",
        slots: [
            BellSlot(number: 1, startHour: 8, startMinute: 0, endHour: 8, endMinute: 40),
            BellSlot(number: 2, startHour: 8, startMinute: 50, endHour: 9, endMinute: 30),
            BellSlot(number: 3, startHour: 9, startMinute: 40, endHour: 10, endMinute: 15),
            BellSlot(number: 4, startHour: 10, startMinute: 35, endHour: 11, endMinute: 10),
            BellSlot(number: 5, startHour: 11, startMinute: 30, endHour: 12, endMinute: 10),
            BellSlot(number: 6, startHour: 12, startMinute: 20, endHour: 13, endMinute: 0),
            BellSlot(number: 7, startHour: 13, startMinute: 10, endHour: 13, endMinute: 50)
        ]
    )

    static let shortened = BellPreset(
        id: "shortened",
        name: "Сокращённые (30 мин)",
        slots: [
            BellSlot(number: 1, startHour: 8, startMinute: 0, endHour: 8, endMinute: 30),
            BellSlot(number: 2, startHour: 8, startMinute: 40, endHour: 9, endMinute: 10),
            BellSlot(number: 3, startHour: 9, startMinute: 20, endHour: 9, endMinute: 50),
            BellSlot(number: 4, startHour: 10, startMinute: 0, endHour: 10, endMinute: 30),
            BellSlot(number: 5, startHour: 10, startMinute: 40, endHour: 11, endMinute: 10),
            BellSlot(number: 6, startHour: 11, startMinute: 20, endHour: 11, endMinute: 50),
            BellSlot(number: 7, startHour: 12, startMinute: 0, endHour: 12, endMinute: 30)
        ]
    )
}

// MARK: - Grade Thresholds

struct GradeThresholds: Codable, Equatable, Sendable {
    var five: Double = 4.6
    var four: Double = 3.6
    var three: Double = 2.6

    func color(for average: Double) -> Color {
        if average >= five { return .green }
        if average >= four { return .blue }
        if average >= three { return .orange }
        return .red
    }

    func color(for mark: Int) -> Color {
        switch mark {
        case 5: return .green
        case 4: return .blue
        case 3: return .orange
        default: return .red
        }
    }
}

// MARK: - Local Store Payload

private struct LocalUserPayload: Codable {
    var homeworkOverrides: [String: Bool] = [:]
    var lessonNotes: [String: String] = [:]
    var lessonPhotos: [String: [String]] = [:]
    var customRooms: [String: String] = [:]
    var cloudCabinets: [String: [String: String]] = [:]
    var manualClassName: String? = nil
    var adminPreviewClass: String? = nil
    var bellPresets: [BellPreset] = [.standard, .shortened]
    var activeBellPresetId: String = BellPreset.standard.id
    var useBellPresetForTimer: Bool = false
    var gradeThresholds: GradeThresholds = GradeThresholds()
    var vacationTitle: String = "Каникулы"
    var vacationDate: Date? = nil
    var aiPromptPrefix: String = "Помоги подробно и понятно разобрать домашнее задание:"
    var newYearModeEnabled: Bool = true
    var uncensoredMode: Bool = false
    var avatarFilename: String? = nil
    var notifyNewMarks: Bool? = nil
    var notifyCancellations: Bool? = nil
    var notifyUAV: Bool? = nil
    var supabaseURL: String? = nil

    // Legacy поля — только для одноразовой миграции в Keychain
    var passcodeHash: String? = nil
    var supabaseAnonKey: String? = nil
}

// MARK: - LocalUserStore

@MainActor
final class LocalUserStore: ObservableObject {
    static let shared = LocalUserStore()

    static let defaultSupabaseURL = "https://fwtkoezubiottwpsklch.supabase.co"
    static let defaultSupabaseAnonKey = "sb_publishable_R0bn_xfYk5G_qPIVo9dsVg_m7m5Ps2d"

    @Published private var payload: LocalUserPayload
    @Published var avatarImage: UIImage?
    @Published var detectedClassName: String = ""
    @Published var detectedSchoolContext: String = ""
    @Published var detectedRegion: String = ""

    private let fileURL: URL
    private let photosDirectoryURL: URL

    var hasCustomSupabase: Bool {
        !(payload.supabaseURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isKrasnodarSchool65: Bool {
        if adminPreviewClass != nil { return true }
        let s = detectedSchoolContext.lowercased()
        let has65 = s.contains("65")
        let reg = detectedRegion.trimmingCharacters(in: .whitespacesAndNewlines)
        let isKrdRegion = reg == "23" || reg.hasPrefix("23")
        let hasKrdText = s.contains("краснодар")
            || s.contains("прикубан")
            || s.contains("дорожн")
            || s.contains("2311")
            || s.contains("\"student_region\":\"23\"")
            || s.contains("\"student_region\":23")
        return has65 && (isKrdRegion || hasKrdText || reg.isEmpty)
    }

    var isUsingDefaultSchool65Cloud: Bool {
        let customKey = (KeychainManager.shared.loadString(for: .supabaseAnonKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return customKey.isEmpty && (isKrasnodarSchool65 || supabaseURL == Self.defaultSupabaseURL)
    }

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.fileURL = docs.appendingPathComponent("holy_diary_user_store.json")
        self.photosDirectoryURL = docs.appendingPathComponent("HomeworkPhotos", isDirectory: true)

        try? FileManager.default.createDirectory(
            at: photosDirectoryURL,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        Self.excludeFromBackup(photosDirectoryURL)

        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(LocalUserPayload.self, from: data) {
            self.payload = decoded
        } else {
            self.payload = LocalUserPayload()
        }

        migrateSensitiveFieldsToKeychain()

        if let filename = self.payload.avatarFilename {
            self.avatarImage = UIImage(contentsOfFile: photosDirectoryURL.appendingPathComponent(filename).path)
        }
    }

    private func migrateSensitiveFieldsToKeychain() {
        var changed = false
        if let legacyKey = payload.supabaseAnonKey, !legacyKey.isEmpty {
            if (KeychainManager.shared.loadString(for: .supabaseAnonKey) ?? "").isEmpty {
                try? KeychainManager.shared.saveString(legacyKey, for: .supabaseAnonKey)
            }
            payload.supabaseAnonKey = nil
            changed = true
        }
        if payload.passcodeHash != nil {
            payload.passcodeHash = nil
            changed = true
        }
        if changed { save() }
    }

    // MARK: - Active Class & Admin Preview

    var effectiveClassName: String {
        if let preview = payload.adminPreviewClass?.trimmingCharacters(in: .whitespacesAndNewlines),
           !preview.isEmpty {
            return preview.uppercased()
        }
        if let manual = payload.manualClassName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !manual.isEmpty {
            return manual.uppercased()
        }
        return detectedClassName.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    var adminPreviewClass: String? {
        get { payload.adminPreviewClass }
        set {
            let clean = newValue?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            payload.adminPreviewClass = (clean?.isEmpty == true) ? nil : clean
            save()
        }
    }

    var manualClassName: String {
        get { payload.manualClassName ?? "" }
        set {
            let clean = newValue.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            payload.manualClassName = clean.isEmpty ? nil : clean
            save()
        }
    }

    var availableCloudClasses: [String] {
        payload.cloudCabinets.keys.sorted()
    }

    func updateCloudCabinets(_ map: [String: [String: String]]) {
        guard !map.isEmpty else { return }
        payload.cloudCabinets = map
        save()
    }

    // MARK: - Name Formatting

    nonisolated static func formattedFullName(_ raw: String?) -> String {
        guard let raw else { return "Ученик" }
        let parts = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
        guard !parts.isEmpty else { return "Ученик" }
        return parts.map { part in
            let lower = part.lowercased()
            return lower.prefix(1).uppercased() + lower.dropFirst()
        }.joined(separator: " ")
    }

    nonisolated static func firstName(from raw: String?) -> String {
        let formatted = formattedFullName(raw)
        let parts = formatted.split(separator: " ")
        if parts.count >= 2 { return String(parts[1]) }
        return parts.first.map(String.init) ?? "Ученик"
    }

    // MARK: - Avatar

    func saveAvatar(_ imageData: Data) {
        if let old = payload.avatarFilename {
            try? FileManager.default.removeItem(at: photoURL(for: old))
        }

        guard let image = UIImage(data: imageData) else { return }
        let cropped = cropSquare(image, maxDimension: 512)
        guard let jpeg = cropped.jpegData(compressionQuality: 0.85) else { return }

        let filename = "avatar_\(UUID().uuidString).jpg"
        let dest = photoURL(for: filename)
        do {
            try jpeg.write(to: dest, options: [.atomic, .completeFileProtection])
            Self.excludeFromBackup(dest)
            payload.avatarFilename = filename
            avatarImage = cropped
            save()
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } catch {
            return
        }
    }

    func removeAvatar() {
        if let old = payload.avatarFilename {
            try? FileManager.default.removeItem(at: photoURL(for: old))
        }
        payload.avatarFilename = nil
        avatarImage = nil
        save()
    }

    private func cropSquare(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let side = min(image.size.width, image.size.height)
        let targetSide = min(side, maxDimension)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: targetSide, height: targetSide))
        return renderer.image { _ in
            let scale = targetSide / side
            let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let origin = CGPoint(x: (targetSide - drawSize.width) / 2, y: (targetSide - drawSize.height) / 2)
            image.draw(in: CGRect(origin: origin, size: drawSize))
        }
    }

    // MARK: - Settings & Supabase

    var notifyNewMarks: Bool {
        get { payload.notifyNewMarks ?? true }
        set { payload.notifyNewMarks = newValue; save() }
    }

    var notifyCancellations: Bool {
        get { payload.notifyCancellations ?? true }
        set { payload.notifyCancellations = newValue; save() }
    }

    var notifyUAV: Bool {
        get { payload.notifyUAV ?? true }
        set { payload.notifyUAV = newValue; save() }
    }

    var supabaseURL: String {
        get {
            let custom = (payload.supabaseURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !custom.isEmpty { return custom }
            return isKrasnodarSchool65 ? Self.defaultSupabaseURL : ""
        }
        set {
            let clean = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            payload.supabaseURL = (clean == Self.defaultSupabaseURL) ? nil : clean
            save()
        }
    }

    var supabaseAnonKey: String {
        get {
            let custom = (KeychainManager.shared.loadString(for: .supabaseAnonKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !custom.isEmpty { return custom }
            if isKrasnodarSchool65 || supabaseURL == Self.defaultSupabaseURL {
                return Self.defaultSupabaseAnonKey
            }
            return ""
        }
        set {
            let clean = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.isEmpty || clean == Self.defaultSupabaseAnonKey {
                KeychainManager.shared.delete(.supabaseAnonKey)
            } else {
                try? KeychainManager.shared.saveString(clean, for: .supabaseAnonKey)
            }
            objectWillChange.send()
        }
    }

    var newYearModeEnabled: Bool {
        get { payload.newYearModeEnabled }
        set { payload.newYearModeEnabled = newValue; save() }
    }

    var uncensoredMode: Bool {
        get { payload.uncensoredMode }
        set { payload.uncensoredMode = newValue; save() }
    }

    // MARK: - Passcode (Keychain + Random Salt + Lockout)

    var isPasscodeEnabled: Bool {
        KeychainManager.shared.loadString(for: .passcodeHash) != nil
    }

    var passcodeLockoutRemainingSeconds: Int {
        guard let until = KeychainManager.shared.loadDouble(for: .passcodeLockoutUntil) else {
            return 0
        }
        return max(0, Int(ceil(until - Date().timeIntervalSince1970)))
    }

    func setPasscode(_ pin: String) {
        let salt = UUID().uuidString + UUID().uuidString
        let hash = Self.stretchedHash(pin: pin, salt: salt)
        try? KeychainManager.shared.saveString(salt, for: .passcodeSalt)
        try? KeychainManager.shared.saveString(hash, for: .passcodeHash)
        KeychainManager.shared.delete(.passcodeFailCount)
        KeychainManager.shared.delete(.passcodeLockoutUntil)
        objectWillChange.send()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func clearPasscode() {
        KeychainManager.shared.delete(.passcodeHash)
        KeychainManager.shared.delete(.passcodeSalt)
        KeychainManager.shared.delete(.passcodeFailCount)
        KeychainManager.shared.delete(.passcodeLockoutUntil)
        objectWillChange.send()
    }

    func verifyPasscode(_ pin: String) -> Bool {
        guard passcodeLockoutRemainingSeconds == 0 else { return false }
        guard let storedHash = KeychainManager.shared.loadString(for: .passcodeHash),
              let salt = KeychainManager.shared.loadString(for: .passcodeSalt) else {
            return true
        }

        let candidate = Self.stretchedHash(pin: pin, salt: salt)
        if candidate == storedHash {
            KeychainManager.shared.delete(.passcodeFailCount)
            KeychainManager.shared.delete(.passcodeLockoutUntil)
            return true
        } else {
            let fails = (KeychainManager.shared.loadInt(for: .passcodeFailCount) ?? 0) + 1
            KeychainManager.shared.saveInt(fails, for: .passcodeFailCount)
            if fails >= 5 {
                let penalty: TimeInterval = fails >= 8 ? 300 : 60
                KeychainManager.shared.saveDouble(
                    Date().timeIntervalSince1970 + penalty,
                    for: .passcodeLockoutUntil
                )
            }
            return false
        }
    }

    private static func stretchedHash(pin: String, salt: String) -> String {
        var current = Data("\(salt)::\(pin)".utf8)
        for _ in 0..<10_000 {
            let digest = SHA256.hash(data: current)
            current = Data(digest)
        }
        return current.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Room Resolution (API -> User Override -> Supabase Cabinets)

    func resolveRoom(subject: String?, date: Date?, apiRoom: String?, className: String? = nil) -> String? {
        if let raw = apiRoom?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty, raw != "-", raw != "—" {
            return raw
        }

        guard let subject else { return nil }
        let normalized = subject.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return nil }

        let weekday = date.map { MySchoolDateHelper.calendar.component(.weekday, from: $0) } ?? 0

        if let weekdayOverride = payload.customRooms["\(normalized)|\(weekday)"], !weekdayOverride.isEmpty {
            return weekdayOverride
        }
        if let subjectOverride = payload.customRooms[normalized], !subjectOverride.isEmpty {
            return subjectOverride
        }

        let targetClass = (className ?? effectiveClassName).uppercased()
        if (isKrasnodarSchool65 || hasCustomSupabase),
           let classRooms = payload.cloudCabinets[targetClass] {
            let canonical = Self.canonicalSubjectKey(normalized)
            if let dayRoom = classRooms["\(canonical)|\(weekday)"], !dayRoom.isEmpty {
                return dayRoom
            }
            if let defaultRoom = classRooms[canonical], !defaultRoom.isEmpty {
                return defaultRoom
            }
        }

        return nil
    }

    func setCustomRoom(_ room: String, for subject: String, weekday: Int? = nil) {
        let normalized = subject.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return }

        let key = weekday.map { "\(normalized)|\($0)" } ?? normalized
        let cleaned = room.trimmingCharacters(in: .whitespacesAndNewlines)

        if cleaned.isEmpty {
            payload.customRooms.removeValue(forKey: key)
        } else {
            payload.customRooms[key] = cleaned
        }
        save()
    }

    private static func canonicalSubjectKey(_ name: String) -> String {
        if name.contains("разг") || name.contains("важн") { return "разговоры" }
        if name.contains("русск") { return "русский" }
        if name.contains("литер") { return "литература" }
        if name.contains("алгебр") || name.contains("геометр") || name.contains("матем") || name.contains("вероятн") || name.contains("статист") { return "математика" }
        if name.contains("истор") { return "история" }
        if name.contains("геогр") { return "география" }
        if name.contains("англ") || name.contains("иностр") { return "английский" }
        if name.contains("физик") { return "физика" }
        if name.contains("обществ") { return "обществознание" }
        if name.contains("хим") { return "химия" }
        if name.contains("биолог") { return "биология" }
        if name.contains("обзр") || name.contains("обж") || name.contains("безопасн") { return "обзр" }
        if name.contains("труд") || name.contains("технолог") { return "труд" }
        if name.contains("информ") { return "информатика" }
        return name
    }

    // MARK: - Homework Completion

    func isHomeworkCompleted(id: String, serverCompleted: Bool) -> Bool {
        payload.homeworkOverrides[id] ?? serverCompleted
    }

    func toggleHomework(id: String, serverCompleted: Bool) {
        let current = isHomeworkCompleted(id: id, serverCompleted: serverCompleted)
        payload.homeworkOverrides[id] = !current
        save()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    // MARK: - Lesson Notes

    func note(for lessonKey: String) -> String {
        payload.lessonNotes[lessonKey] ?? ""
    }

    func setNote(_ text: String, for lessonKey: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            payload.lessonNotes.removeValue(forKey: lessonKey)
        } else {
            payload.lessonNotes[lessonKey] = text
        }
        save()
    }

    // MARK: - Local Homework Photos (EXIF stripped + encrypted on disk)

    func photoFilenames(for key: String) -> [String] {
        payload.lessonPhotos[key] ?? []
    }

    func photoURL(for filename: String) -> URL {
        photosDirectoryURL.appendingPathComponent(filename)
    }

    func loadImage(filename: String) -> UIImage? {
        UIImage(contentsOfFile: photoURL(for: filename).path)
    }

    func addPhoto(_ imageData: Data, for key: String) {
        guard let image = UIImage(data: imageData) else { return }
        let renderer = UIGraphicsImageRenderer(size: image.size)
        let cleanImage = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        guard let compressed = cleanImage.jpegData(compressionQuality: 0.78) else { return }

        let filename = "\(UUID().uuidString).jpg"
        let destination = photoURL(for: filename)

        do {
            try compressed.write(to: destination, options: [.atomic, .completeFileProtection])
            Self.excludeFromBackup(destination)
            var list = payload.lessonPhotos[key] ?? []
            list.append(filename)
            payload.lessonPhotos[key] = list
            save()
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } catch {
            return
        }
    }

    func deletePhoto(filename: String, for key: String) {
        try? FileManager.default.removeItem(at: photoURL(for: filename))
        if var list = payload.lessonPhotos[key] {
            list.removeAll { $0 == filename }
            if list.isEmpty {
                payload.lessonPhotos.removeValue(forKey: key)
            } else {
                payload.lessonPhotos[key] = list
            }
            save()
        }
    }

    // MARK: - Bell Presets

    var bellPresets: [BellPreset] {
        get { payload.bellPresets }
        set { payload.bellPresets = newValue; save() }
    }

    var activeBellPresetId: String {
        get { payload.activeBellPresetId }
        set { payload.activeBellPresetId = newValue; save() }
    }

    var useBellPresetForTimer: Bool {
        get { payload.useBellPresetForTimer }
        set { payload.useBellPresetForTimer = newValue; save() }
    }

    var activeBellPreset: BellPreset {
        payload.bellPresets.first(where: { $0.id == payload.activeBellPresetId }) ?? .standard
    }

    func updateBellSlot(_ slot: BellSlot, in presetId: String) {
        guard let pIndex = payload.bellPresets.firstIndex(where: { $0.id == presetId }),
              let sIndex = payload.bellPresets[pIndex].slots.firstIndex(where: { $0.id == slot.id }) else {
            return
        }
        payload.bellPresets[pIndex].slots[sIndex] = slot
        save()
    }

    func resetBellPresets() {
        payload.bellPresets = [.standard, .shortened]
        payload.activeBellPresetId = BellPreset.standard.id
        save()
    }

    // MARK: - Grade Thresholds & Vacation & AI Prompt

    var gradeThresholds: GradeThresholds {
        get { payload.gradeThresholds }
        set { payload.gradeThresholds = newValue; save() }
    }

    var vacationTitle: String {
        get { payload.vacationTitle }
        set { payload.vacationTitle = newValue; save() }
    }

    var vacationDate: Date? {
        get { payload.vacationDate }
        set { payload.vacationDate = newValue; save() }
    }

    var aiPromptPrefix: String {
        get { payload.aiPromptPrefix }
        set { payload.aiPromptPrefix = newValue; save() }
    }

    func copyHomeworkForAI(subject: String, homeworkText: String) {
        let prompt = """
        \(payload.aiPromptPrefix)
        Предмет: \(subject)
        Задание: \(homeworkText)
        """
        UIPasteboard.general.string = prompt
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    // MARK: - Wipe Everything

    func wipeAllData() {
        try? FileManager.default.removeItem(at: fileURL)
        try? FileManager.default.removeItem(at: photosDirectoryURL)
        try? FileManager.default.createDirectory(
            at: photosDirectoryURL,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        Self.excludeFromBackup(photosDirectoryURL)
        payload = LocalUserPayload()
        avatarImage = nil
        detectedClassName = ""
        detectedSchoolContext = ""
        detectedRegion = ""
    }

    // MARK: - Persistence

    private func save() {
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
            Self.excludeFromBackup(fileURL)
        }
    }

    private static func excludeFromBackup(_ url: URL) {
        var mutable = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutable.setResourceValues(values)
    }
}