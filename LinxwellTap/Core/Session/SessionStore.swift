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

    /// Clerk has an active signed-in user (mirrors `useAuth().isSignedIn`).
    var isSignedIn: Bool = false
    var tenantId: String?
    var role: AppRole?
    var onboardingComplete: Bool = false
    var isHydrated: Bool = false

    // MARK: - Guest state

    var isGuest: Bool = false
    var guestToken: String?
    var guestWorkspaceId: String?
    var guestOnboardingComplete: Bool = false

    /// Bumped on sign-out / sign-in so screens can drop cached data.
    private(set) var generation = 0

    // MARK: - Derived

    var isAuthenticated: Bool {
        tenantId != nil && !isGuest
    }

    /// Mirrors the RN hooks' `enabled: !!tenantId` — tenant-scoped queries only run when true.
    var hasTenant: Bool { tenantId != nil }

    // MARK: - Clerk token provider (set by auth layer)

    @ObservationIgnored private var _clerkTokenProvider: ((String?) async -> String?)?

    /// `provider(template)` returns a Clerk JWT; `nil` template = the standard session token.
    func setClerkTokenProvider(_ provider: @escaping (String?) async -> String?) {
        _clerkTokenProvider = provider
    }

    /// Get a fresh Clerk JWT for API requests. Returns nil for guests.
    /// - Parameter template: Clerk JWT template. The Linxwell API verifies standard session
    ///   tokens (`nil`); direct Supabase reads need the `supabase` template.
    func clerkToken(template: String? = nil) async -> String? {
        guard isSignedIn else { return nil }
        return await _clerkTokenProvider?(template)
    }

    // MARK: - Authenticated session

    func setSession(tenantId: String?, role: AppRole?, onboardingComplete: Bool) {
        if self.tenantId != tenantId { generation += 1 }
        self.isSignedIn = true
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
        generation += 1
        self.isSignedIn = false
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

    func setGuestOnboardingComplete(_ complete: Bool) {
        guestOnboardingComplete = complete
    }

    // MARK: - Restore guest from Keychain (signed-out launch)

    func restoreGuestFromKeychain() {
        guard tenantId == nil else { return }
        if let storedToken = GuestSessionManager.getStoredToken() {
            setGuestSession(token: storedToken, workspaceId: nil)
            guestOnboardingComplete = GuestSessionManager.isOnboarded()
        }
        isHydrated = true
    }
}

// MARK: - Types

enum AppRole: String, Codable {
    case owner
    case manager
    case staff
}
