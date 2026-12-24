import Foundation
import SwiftUI
import UIKit

@MainActor
final class AppViewModel: ObservableObject {
    @Published var isAuthenticated: Bool = false
    @Published var isLocked: Bool = false
    @Published var isLoading: Bool = false
    @Published var needsManualLogin: Bool = false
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

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true

        snapshot = DiaryCacheStore.shared.loadSnapshot()
        isAuthenticated = KeychainManager.shared.hasActiveSessionCookie() || snapshot != nil
        hasTOTPConfig = SilentAutoLoginCoordinator.hasStoredCredentials

        if isAuthenticated && (faceIDEnabled || LocalUserStore.shared.isPasscodeEnabled) {
            isLocked = true
            if faceIDEnabled {
                await unlockWithBiometrics()
            }
        }

        if KeychainManager.shared.hasActiveSessionCookie() {
            await refreshData()
        }
    }

    func unlockWithBiometrics() async {
        guard isLocked else { return }
        let result = await BiometricAuthManager.shared.authenticate()
        switch result {
        case .success, .unavailable:
            isLocked = false
            triggerHaptic(.success)
        case .cancelled:
            break
        case .failed(let message):
            errorMessage = message
            triggerHaptic(.error)
        }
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
            let fresh = try await MySchoolAPIClient.shared.fetchFullSnapshot()
            snapshot = fresh
            isAuthenticated = true
            DiaryCacheStore.shared.saveSnapshot(fresh)
            statusMessage = nil
            triggerHaptic(.success)
        } catch let apiError as MySchoolAPIError {
            switch apiError {
            case .unauthorized, .missingCookies:
                await handleUnauthorized()
            default:
                errorMessage = apiError.localizedDescription
                statusMessage = nil
                triggerHaptic(.error)
            }
        } catch {
            errorMessage = error.localizedDescription
            statusMessage = nil
            triggerHaptic(.error)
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

        // Проверяем, что TOTP-ключ валидный до сохранения
        _ = try TOTPGenerator.generateCode(secret: cleanSecret)

        try KeychainManager.shared.saveString(cleanLogin, for: .gosuslugiLogin)
        try KeychainManager.shared.saveString(password, for: .gosuslugiPassword)
        try KeychainManager.shared.saveString(cleanSecret, for: .totpSecret)
        hasTOTPConfig = true
        triggerHaptic(.success)
    }

    func clearAutoLoginCredentials() {
        KeychainManager.shared.delete(.gosuslugiLogin)
        KeychainManager.shared.delete(.gosuslugiPassword)
        KeychainManager.shared.delete(.totpSecret)
        hasTOTPConfig = false
    }

    func logout() async {
        KeychainManager.shared.clearSession()
        DiaryCacheStore.shared.clear()
        await GosuslugiCookieHelper.clearWebViewData()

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