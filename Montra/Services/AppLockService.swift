import Foundation
import LocalAuthentication
import Observation

/// Face ID / Touch ID / passcode gate. The "enabled" flag lives in the Keychain
/// (not in the database or UserDefaults) so it cannot be flipped by editing app data.
@MainActor
@Observable
final class AppLockService {
    static let keychainKey = "appLockEnabled"

    private let store: SecureStoring
    private(set) var isLocked: Bool
    private(set) var isEnabled: Bool
    var lastError: String?
    private var isAuthenticating = false

    init(store: SecureStoring = KeychainService(), forceDisabled: Bool = false) {
        self.store = store
        let enabled = !forceDisabled && store.bool(for: Self.keychainKey)
        self.isEnabled = enabled
        self.isLocked = enabled          // locked at cold launch
    }

    var biometryName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Passcode"
        }
    }

    func lockIfEnabled() {
        if isEnabled { isLocked = true }
    }

    func unlock() async {
        guard isEnabled, isLocked, !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        if await authenticate(reason: "Unlock Montra") { isLocked = false }
    }

    /// Enabling requires a successful authentication, so a user can't lock themselves
    /// out on a device with no passcode/biometrics.
    @discardableResult
    func setEnabled(_ enabled: Bool) async -> Bool {
        lastError = nil
        if enabled == isEnabled { return true }
        guard await authenticate(reason: enabled ? "Enable app lock" : "Disable app lock") else { return false }
        do {
            try store.setBool(enabled, for: Self.keychainKey)
            isEnabled = enabled
            isLocked = false
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    private func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            lastError = error?.localizedDescription ?? "No passcode or biometrics set up on this device."
            return false
        }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            if ok { lastError = nil }
            return ok
        } catch {
            lastError = (error as NSError).code == LAError.userCancel.rawValue ? nil : error.localizedDescription
            return false
        }
    }
}
