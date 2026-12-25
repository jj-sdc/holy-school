import Foundation
import LocalAuthentication

enum BiometricAuthResult: Equatable, Sendable {
    case success
    case cancelled
    case unavailable
    case failed(String)
}

final class BiometricAuthManager: @unchecked Sendable {
    static let shared = BiometricAuthManager()

    private let legacyEnabledKey = "holydiary.faceid.enabled"

    private init() {
        migrateFromUserDefaultsIfNeeded()
    }

    var isEnabled: Bool {
        get { KeychainManager.shared.loadBool(for: .faceIDEnabled) ?? false }
        set { KeychainManager.shared.saveBool(newValue, for: .faceIDEnabled) }
    }

    var biometryDisplayName: String {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return "Код-пароль"
        }
        switch context.biometryType {
        case .faceID:
            return "Face ID"
        case .touchID:
            return "Touch ID"
        default:
            return "Код-пароль"
        }
    }

    func canAuthenticate() -> Bool {
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    func authenticate(reason: String = "Подтверди вход в holy diary") async -> BiometricAuthResult {
        let context = LAContext()
        context.localizedCancelTitle = "Отмена"

        var policyError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &policyError) else {
            return .unavailable
        }

        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: reason
            )
            return success ? .success : .failed("Не удалось подтвердить личность")
        } catch let error as LAError {
            switch error.code {
            case .userCancel, .appCancel, .systemCancel:
                return .cancelled
            case .biometryNotAvailable, .biometryNotEnrolled, .passcodeNotSet:
                return .unavailable
            default:
                return .failed(error.localizedDescription)
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private func migrateFromUserDefaultsIfNeeded() {
        if KeychainManager.shared.loadBool(for: .faceIDEnabled) == nil,
           UserDefaults.standard.object(forKey: legacyEnabledKey) != nil {
            let oldValue = UserDefaults.standard.bool(forKey: legacyEnabledKey)
            KeychainManager.shared.saveBool(oldValue, for: .faceIDEnabled)
            UserDefaults.standard.removeObject(forKey: legacyEnabledKey)
        }
    }
}