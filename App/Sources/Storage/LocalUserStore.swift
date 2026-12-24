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
    var bellPresets: [BellPreset] = [.standard, .shortened]
    var activeBellPresetId: String = BellPreset.standard.id
    var useBellPresetForTimer: Bool = false
    var gradeThresholds: GradeThresholds = GradeThresholds()
    var vacationTitle: String = "Каникулы"
    var vacationDate: Date? = nil
    var aiPromptPrefix: String = "Помоги подробно и понятно разобрать домашнее задание:"
    var newYearModeEnabled: Bool = true
    var avatarFilename: String? = nil
    var passcodeHash: String? = nil
    var notifyNewMarks: Bool? = nil
    var notifyCancellations: Bool? = nil
    var notifyUAV: Bool? = nil
    var supabaseURL: String? = nil
    var supabaseAnonKey: String? = nil
}

// MARK: - LocalUserStore

@MainActor
final class LocalUserStore: ObservableObject {
    static let shared = LocalUserStore()

    @Published private var payload: LocalUserPayload
    @Published var avatarImage: UIImage?

    private let fileURL: URL
    private let photosDirectoryURL: URL

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.fileURL = docs.appendingPathComponent("holy_diary_user_store.json")
        self.photosDirectoryURL = docs.appendingPathComponent("HomeworkPhotos", isDirectory: true)

        try? FileManager.default.createDirectory(
            at: photosDirectoryURL,
            withIntermediateDirectories: true
        )

        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(LocalUserPayload.self, from: data) {
            self.payload = decoded
        } else {
            self.payload = LocalUserPayload()
        }

        if let filename = self.payload.avatarFilename {
            self.avatarImage = UIImage(contentsOfFile: photosDirectoryURL.appendingPathComponent(filename).path)
        }
    }

    // MARK: - Name Formatting (no ALL CAPS)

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
        if parts.count >= 2 {
            return String(parts[1])
        }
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
        do {
            try jpeg.write(to: photoURL(for: filename), options: .atomic)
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

    // MARK: - New Year Mode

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
        get { payload.supabaseURL ?? "https://fwtkoezubiottwpsklch.supabase.co" }
        set { payload.supabaseURL = newValue; save() }
    }

    var supabaseAnonKey: String {
        get { payload.supabaseAnonKey ?? "" }
        set { payload.supabaseAnonKey = newValue; save() }
    }
    var newYearModeEnabled: Bool {
        get { payload.newYearModeEnabled }
        set {
            payload.newYearModeEnabled = newValue
            save()
        }
    }

    // MARK: - Passcode (4-digit PIN)

    var isPasscodeEnabled: Bool {
        payload.passcodeHash != nil
    }

    func setPasscode(_ pin: String) {
        payload.passcodeHash = Self.hashPin(pin)
        save()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func clearPasscode() {
        payload.passcodeHash = nil
        save()
    }

    func verifyPasscode(_ pin: String) -> Bool {
        guard let stored = payload.passcodeHash else { return true }
        return stored == Self.hashPin(pin)
    }

    private static func hashPin(_ pin: String) -> String {
        let salted = "holydiary.pin.v1::" + pin
        let digest = SHA256.hash(data: Data(salted.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Room Resolution (9Б defaults + user overrides)

    func resolveRoom(subject: String?, date: Date?, apiRoom: String?) -> String? {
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

        return Self.defaultRoom9B(normalizedSubject: normalized, weekday: weekday)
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

    private static func defaultRoom9B(normalizedSubject name: String, weekday: Int) -> String? {
        if name.contains("физкульт") || name.contains("физическ") {
            return nil
        }
        if name.contains("русск") {
            switch weekday {
            case 3: return "208н"
            case 4: return "203н"
            case 6: return "215"
            default: return "215"
            }
        }
        if name.contains("литер") {
            switch weekday {
            case 2: return "210"
            case 4: return "203н"
            case 6: return "215"
            default: return "210"
            }
        }
        if name.contains("истор") {
            switch weekday {
            case 4: return "208н"
            case 5: return "308"
            default: return "308"
            }
        }
        if name.contains("геогр") {
            switch weekday {
            case 5: return "306"
            case 6: return "305"
            default: return "306"
            }
        }
        if name.contains("хим") || name.contains("разг") || name.contains("важн") {
            return "112"
        }
        if name.contains("физик") {
            return "109"
        }
        if name.contains("алгебр") || name.contains("геометр") || name.contains("матем") || name.contains("вероятн") || name.contains("статист") {
            return "205"
        }
        if name.contains("информ") {
            return "216/222"
        }
        if name.contains("обзр") || name.contains("обж") || name.contains("безопасн") {
            return "106"
        }
        if name.contains("обществ") {
            return "322"
        }
        if name.contains("биолог") {
            return "107"
        }
        if name.contains("англ") || name.contains("иностр") {
            return "104/105"
        }
        if name.contains("труд") || name.contains("технолог") {
            return "116"
        }
        return nil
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

    // MARK: - Local Homework Photos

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
        let finalData: Data
        if let image = UIImage(data: imageData),
           let compressed = image.jpegData(compressionQuality: 0.78) {
            finalData = compressed
        } else {
            finalData = imageData
        }

        let filename = "\(UUID().uuidString).jpg"
        let destination = photoURL(for: filename)

        do {
            try finalData.write(to: destination, options: .atomic)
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
        set {
            payload.bellPresets = newValue
            save()
        }
    }

    var activeBellPresetId: String {
        get { payload.activeBellPresetId }
        set {
            payload.activeBellPresetId = newValue
            save()
        }
    }

    var useBellPresetForTimer: Bool {
        get { payload.useBellPresetForTimer }
        set {
            payload.useBellPresetForTimer = newValue
            save()
        }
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
        set {
            payload.gradeThresholds = newValue
            save()
        }
    }

    var vacationTitle: String {
        get { payload.vacationTitle }
        set {
            payload.vacationTitle = newValue
            save()
        }
    }

    var vacationDate: Date? {
        get { payload.vacationDate }
        set {
            payload.vacationDate = newValue
            save()
        }
    }

    var aiPromptPrefix: String {
        get { payload.aiPromptPrefix }
        set {
            payload.aiPromptPrefix = newValue
            save()
        }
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

    // MARK: - Persistence

    private func save() {
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}