import Foundation
import Observation

/// Session store — replaces Zustand useSessionStore.
///
/// Holds auth state synced from Clerk publicMetadata (authenticated)
/// or guest token (guest). Used by route guards, permissions, and API client.
///
/// Clerk publicMetadata shape:
///   { tenant_id: string, role: "owner" | "manager" | "staff", onboarding_complete: bool }
@Observable
final class SessionStore {

    // MARK: - Auth state

    var tenantId: String?
    var role: AppRole?
    var onboardingComplete: Bool = false
    var isHydrated: Bool = false

    // MARK: - Guest state

    var isGuest: Bool = false
    var guestToken: String?
    var guestWorkspaceId: String?
    var guestOnboardingComplete: Bool = false

    // MARK: - Derived

    var isAuthenticated: Bool {
        tenantId != nil && !isGuest
    }

    // MARK: - Clerk token provider (set by auth layer)

    private var _clerkTokenProvider: (() async -> String?)?

    func setClerkTokenProvider(_ provider: @escaping () async -> String?) {
        _clerkTokenProvider = provider
    }

    /// Get a fresh Clerk JWT for API requests. Returns nil for guests.
    func clerkToken() async -> String? {
        await _clerkTokenProvider?()
    }

    // MARK: - Authenticated session

    func setSession(tenantId: String, role: AppRole, onboardingComplete: Bool) {
        self.tenantId = tenantId
        self.role = role
        self.onboardingComplete = onboardingComplete
        self.isHydrated = true

        // Clear guest fields — can't be both
        self.isGuest = false
        self.guestToken = nil
        self.guestWorkspaceId = nil
        self.guestOnboardingComplete = false
    }

    func clearSession() {
        self.tenantId = nil
        self.role = nil
        self.onboardingComplete = false
        self.isHydrated = true

        self.isGuest = false
        self.guestToken = nil
        self.guestWorkspaceId = nil
        self.guestOnboardingComplete = false
    }

    // MARK: - Guest session

    func setGuestSession(token: String, workspaceId: String?) {
        self.isGuest = true
        self.guestToken = token
        self.guestWorkspaceId = workspaceId
        self.isHydrated = true
    }

    func clearGuestSession() {
        self.isGuest = false
        self.guestToken = nil
        self.guestWorkspaceId = nil
        self.guestOnboardingComplete = false
        self.isHydrated = true
    }

    // MARK: - Hydrate from Keychain on launch

    func hydrate() async {
        // Check for stored guest token
        if let storedToken = KeychainManager.get(KeychainManager.guestTokenKey) {
            let onboarded = KeychainManager.get(KeychainManager.guestOnboardedKey) == "1"
            self.isGuest = true
            self.guestToken = storedToken
            self.guestOnboardingComplete = onboarded
        }

        self.isHydrated = true
    }
}

// MARK: - Types

enum AppRole: String, Codable {
    case owner
    case manager
    case staff
}
