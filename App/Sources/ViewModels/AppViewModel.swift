import Foundation
import SwiftUI
import UIKit

@MainActor
final class AppViewModel: ObservableObject {
    @Published var isAuthenticated: Bool
    @Published var isLocked: Bool
    @Published var isLoading: Bool = false
    @Published var needsManualLogin: Bool = false
    @Published var loginWithMesh: Bool = false
    @Published var faceIDNeedsRetry: Bool = false
    @Published var statusMessage: String?
    @Published var errorMessage: String?
    @Published var snapshot: DiarySnapshot?

    @Published var faceIDEnabled: Bool = BiometricAuthManager.shared.isEnabled {
        didSet {
            BiometricAuthManager.shared.isEnabled = faceIDEnabled
        }
    }

    @Published var hasTOTPConfig: Bool = SilentAutoLoginCoordinator.hasStoredCredentials

    private var didBootstrap = false
    private var isAuthenticatingBiometrics = false

    init() {
        let cached = DiaryCacheStore.shared.loadSnapshot()
        let authed = KeychainManager.shared.hasActiveSessionCookie() || cached != nil
        let faceID = BiometricAuthManager.shared.isEnabled
        let hasPin = LocalUserStore.shared.isPasscodeEnabled

        self.snapshot = cached
        self.isAuthenticated = authed
        self.isLocked = authed && (faceID || hasPin)

        updateDetectedSchool(from: cached)
    }

    private func updateDetectedSchool(from snap: DiarySnapshot?) {
        guard let snap else { return }
        if let cls = snap.classes.first?.displayClassName, !cls.isEmpty {
            LocalUserStore.shared.detectedClassName = cls
        }
        LocalUserStore.shared.detectedRegion = snap.student.studentRegion?.value ?? ""
        var parts: [String] = []
        if let data = try? JSONEncoder().encode(snap.classes),
           let str = String(data: data, encoding: .utf8) {
            parts.append(str)
        }
        if let data = try? JSONEncoder().encode(snap.student),
           let str = String(data: data, encoding: .utf8) {
            parts.append(str)
        }
        LocalUserStore.shared.detectedSchoolContext = parts.joined(separator: " ")

        let schoolName = snap.classes.first?.shortName ?? "nil"
        AppLogger.shared.log(
            "SCHOOL",
            "class=\(LocalUserStore.shared.detectedClassName) · region=\(LocalUserStore.shared.detectedRegion) · name=\(schoolName) · is65=\(LocalUserStore.shared.isKrasnodarSchool65)"
        )
        let razg = snap.lessons.filter { ($0.subjectName ?? "").lowercased().contains("разг") || ($0.subjectName ?? "").lowercased().contains("важн") }
        AppLogger.shared.log("LESSONS", "total=\(snap.lessons.count) · разговоры_в_API=\(razg.count)")
        for l in razg.prefix(5) {
            AppLogger.shared.log("RAZG", "subj=\(l.subjectName ?? "?") · start=\(l.startDatetime ?? "nil") · active=\(l.active?.value.description ?? "nil")")
        }
    }

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true

        hasTOTPConfig = SilentAutoLoginCoordinator.hasStoredCredentials
        NotificationManager.shared.configure()
        Task { await NotificationManager.shared.syncCloudEvents(store: LocalUserStore.shared) }

        if KeychainManager.shared.hasActiveSessionCookie() {
            Task { [weak self] in
                await self?.refreshData()
            }
        }

        if isLocked && faceIDEnabled {
            await unlockWithBiometrics()
        }
    }

    func lockImmediatelyIfNeeded() {
        guard isAuthenticated else { return }
        if faceIDEnabled || LocalUserStore.shared.isPasscodeEnabled {
            isLocked = true
            faceIDNeedsRetry = false
        }
    }

    func handleReturnFromBackground() async {
        guard isAuthenticated else { return }
        lockImmediatelyIfNeeded()
        if isLocked && faceIDEnabled {
            await unlockWithBiometrics()
        }
    }

    func unlockWithBiometrics() async {
        guard isLocked, !isAuthenticatingBiometrics else { return }
        isAuthenticatingBiometrics = true
        faceIDNeedsRetry = false

        defer { isAuthenticatingBiometrics = false }

        let result = await BiometricAuthManager.shared.authenticate()
        switch result {
        case .success:
            withAnimation(.easeOut(duration: 0.2)) {
                isLocked = false
            }
            triggerHaptic(.success)
        case .unavailable:
            if !LocalUserStore.shared.isPasscodeEnabled {
                withAnimation(.easeOut(duration: 0.2)) {
                    isLocked = false
                }
            } else {
                faceIDNeedsRetry = false
            }
        case .cancelled:
            faceIDNeedsRetry = true
        case .failed(let message):
            errorMessage = message
            faceIDNeedsRetry = true
            triggerHaptic(.error)
        }
    }

    func verifyOwner(reason: String) async -> Bool {
        if faceIDEnabled || BiometricAuthManager.shared.canAuthenticate() {
            let res = await BiometricAuthManager.shared.authenticate(reason: reason)
            return res == .success
        }
        return true
    }

    func handleWebLoginSuccess() async {
        isAuthenticated = true
        needsManualLogin = false
        errorMessage = nil
        statusMessage = "Сессия сохранена, гружу дневник..."
        triggerHaptic(.success)
        SessionKeepAliveManager.shared.scheduleNextRefresh()
        await refreshData()
    }

    func refreshData() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        statusMessage = "Обновляю данные..."

        defer {
            isLoading = false
        }

        do {
            let previous = snapshot
            let isMesh = KeychainManager.shared.loadString(for: .diaryProvider) == "mesh"
            let fresh: DiarySnapshot
            if isMesh {
                fresh = try await MeshAPIClient.shared.fetchFullSnapshot()
            } else {
                fresh = try await MySchoolAPIClient.shared.fetchFullSnapshot()
            }
            snapshot = fresh
            isAuthenticated = true
            updateDetectedSchool(from: fresh)
            DiaryCacheStore.shared.saveSnapshot(fresh)
            NotificationManager.shared.processSnapshotDiff(old: previous, new: fresh, store: LocalUserStore.shared)
            Task { await NotificationManager.shared.syncCloudEvents(store: LocalUserStore.shared) }
            statusMessage = nil
            triggerHaptic(.success)
        } catch is CancellationError {
            statusMessage = nil
        } catch let apiError as MySchoolAPIError {
            switch apiError {
            case .unauthorized, .missingCookies:
                await handleUnauthorized()
            default:
                if !apiError.localizedDescription.lowercased().contains("cancelled") {
                    errorMessage = apiError.localizedDescription
                    triggerHaptic(.error)
                }
                statusMessage = nil
            }
        } catch {
            let ns = error as NSError
            if ns.code != NSURLErrorCancelled && !error.localizedDescription.lowercased().contains("cancelled") {
                errorMessage = error.localizedDescription
                triggerHaptic(.error)
            }
            statusMessage = nil
        }
    }

    private func handleUnauthorized() async {
        if SilentAutoLoginCoordinator.hasStoredCredentials {
            statusMessage = "Сессия истекла — пробую тихий авто-вход..."
            let autoResult = await SilentAutoLoginCoordinator.shared.performSilentLoginIfConfigured()

            switch autoResult {
            case .success:
                do {
                    let fresh = try await MySchoolAPIClient.shared.fetchFullSnapshot()
                    snapshot = fresh
                    isAuthenticated = true
                    updateDetectedSchool(from: fresh)
                    DiaryCacheStore.shared.saveSnapshot(fresh)
                    statusMessage = nil
                    triggerHaptic(.success)
                    return
                } catch {
                    errorMessage = error.localizedDescription
                }
            case .captchaRequired:
                errorMessage = "Госуслуги попросили капчу — войди вручную."
                needsManualLogin = true
            case .missingCredentials:
                needsManualLogin = true
            case .failed(let reason):
                errorMessage = "Авто-вход не сработал: \(reason)"
                needsManualLogin = true
            }
        } else {
            errorMessage = "Сессия истекла. Войди через Госуслуги."
            needsManualLogin = true
        }

        statusMessage = nil
        triggerHaptic(.warning)
    }

    func saveAutoLoginCredentials(login: String, password: String, totpSecret: String) throws {
        let cleanLogin = login.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSecret = TOTPGenerator.normalizeSecret(totpSecret)

        _ = try TOTPGenerator.generateCode(secret: cleanSecret)

        try KeychainManager.shared.saveString(cleanLogin, for: .gosuslugiLogin)
        try KeychainManager.shared.saveString(password, for: .gosuslugiPassword)
        try KeychainManager.shared.saveString(cleanSecret, for: .totpSecret)
        hasTOTPConfig = true
        triggerHaptic(.success)
    }

    func clearAutoLoginCredentials() {
        KeychainManager.shared.clearAutoLogin()
        hasTOTPConfig = false
    }

    func logout() async {
        KeychainManager.shared.clearSession()
        KeychainManager.shared.clearAutoLogin()
        DiaryCacheStore.shared.clear()
        await GosuslugiCookieHelper.clearWebViewData()

        hasTOTPConfig = false
        snapshot = nil
        isAuthenticated = false
        isLocked = false
        needsManualLogin = false
        errorMessage = nil
        statusMessage = nil
    }

    func wipeAllData() async {
        KeychainManager.shared.clearAll()
        DiaryCacheStore.shared.clear()
        LocalUserStore.shared.wipeAllData()
        ThemeManager.shared.resetToDefault()
        await GosuslugiCookieHelper.clearWebViewData()

        faceIDEnabled = false
        hasTOTPConfig = false
        snapshot = nil
        isAuthenticated = false
        isLocked = false
        needsManualLogin = false
        errorMessage = nil
        statusMessage = nil
    }

    private func triggerHaptic(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(type)
    }
}