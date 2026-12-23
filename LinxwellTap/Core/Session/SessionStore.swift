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
    /// Clerk user id. Paired scanners belong to the user, not the tenant.
    private(set) var userId: String?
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

    // MARK: - Current location

    /// The `tap_locations` id the app is working in. Not the same thing as `tenantId`.
    /// Chosen on this phone only: making it the account's primary location would change what
    /// customers see on Taps that have no location.
    /// Nil until locations are first fetched (see `APIClient.currentLocationId()`).
    private(set) var currentLocationId: String?
    /// Bumped when the current location changes, so screens holding the old one's data can reset.
    private(set) var locationRevision = 0

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private var savedLocationKey: String? {
        if let userId { return "selectedLocation.\(userId)" }
        return guestToken == nil ? nil : "selectedLocation.guest"
    }

    /// The location last picked on this phone by this user.
    var savedLocationId: String? { savedLocationKey.flatMap { defaults.string(forKey: $0) } }

    /// The user picked this location: use it now and after a relaunch.
    func selectLocation(_ id: String) {
        if let savedLocationKey { defaults.set(id, forKey: savedLocationKey) }
        setCurrentLocation(id, switched: true)
    }

    private func forgetSavedLocation() {
        if let savedLocationKey { defaults.removeObject(forKey: savedLocationKey) }
    }

    /// `switched`: the user picked this location, so even a first known value is a change.
    func setCurrentLocation(_ id: String?, switched: Bool = false) {
        guard id != currentLocationId else { return }
        if switched || currentLocationId != nil { locationRevision += 1 }
        currentLocationId = id
    }

    // MARK: - Derived

    var isAuthenticated: Bool {
        tenantId != nil && !isGuest
    }

    /// Mirrors the RN hooks' `enabled: !!tenantId` — tenant-scoped queries only run when true.
    var hasTenant: Bool { tenantId != nil }

    /// Locations can be read by accounts and by guests.
    var canLoadLocations: Bool { hasTenant || (isGuest && guestToken != nil) }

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

    func setSession(userId: String? = nil, tenantId: String?, role: AppRole?, onboardingComplete: Bool) {
        if self.tenantId != tenantId || self.userId != userId {
            generation += 1
            setCurrentLocation(nil)
        }
        self.isSignedIn = true
        self.userId = userId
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
        forgetSavedLocation()
        setCurrentLocation(nil)
        self.isSignedIn = false
        self.userId = nil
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
        forgetSavedLocation()
        setCurrentLocation(nil)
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
