import Foundation
import UserNotifications
import UIKit
import Observation

/// Push notification registration — replaces expo-notifications.
///
/// Registers APNs device token with the backend via POST /api/mobile/push-token.
/// Uses native UserNotifications framework instead of Expo push tokens.
@Observable
final class PushNotificationManager: NSObject {
    private(set) var isRegistered = false
    private(set) var deviceToken: String?

    private var hasRegisteredWithBackend = false

    /// Request notification permission and register for APNs.
    func requestPermissionAndRegister() async {
        let center = UNUserNotificationCenter.current()

        do {
            let granted = try await center.requestAuthorization(options: [.alert, .badge, .sound])
            guard granted else { return }

            // Register with APNs — triggers didRegisterForRemoteNotificationsWithDeviceToken
            await MainActor.run {
                UIApplication.shared.registerForRemoteNotifications()
            }
        } catch {
            print("[Push] Permission request failed: \(error)")
        }
    }

    /// Called by AppDelegate when APNs token is received.
    func didRegisterForRemoteNotifications(deviceToken data: Data) {
        let token = data.map { String(format: "%02.2hhx", $0) }.joined()
        self.deviceToken = token
        self.isRegistered = true

        // Store token to avoid re-registration
        KeychainManager.set(KeychainManager.pushTokenKey, value: token)
    }

    /// Register the device token with the backend.
    func registerWithBackend(api: APIClient) async {
        guard let token = deviceToken, !hasRegisteredWithBackend else { return }

        do {
            try await api.send(
                APIRoutes.Push.token,
                method: .post,
                body: PushTokenRequest(pushToken: token, platform: "ios")
            )
            hasRegisteredWithBackend = true
        } catch {
            print("[Push] Backend registration failed: \(error)")
        }
    }

    /// Unregister the device token from the backend (e.g., on sign-out).
    func unregisterFromBackend(api: APIClient) async {
        guard let token = deviceToken else { return }

        do {
            try await api.send(
                APIRoutes.Push.token,
                method: .delete,
                body: PushTokenRequest(pushToken: token, platform: "ios")
            )
            hasRegisteredWithBackend = false
            KeychainManager.delete(KeychainManager.pushTokenKey)
        } catch {
            print("[Push] Backend unregistration failed: \(error)")
        }
    }

    /// Check if we have a stored token from a previous session.
    func checkExistingRegistration() {
        if let stored = KeychainManager.get(KeychainManager.pushTokenKey) {
            deviceToken = stored
            isRegistered = true
        }
    }
}

// MARK: - Types

/// Matches RN `use-push-notifications.ts` body: `{ pushToken, platform }`.
private struct PushTokenRequest: Encodable {
    let pushToken: String
    let platform: String
}
