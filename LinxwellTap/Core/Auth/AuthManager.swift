import Foundation
import Observation
import Clerk
import os
import AuthenticationServices

/// Unified-log channel for auth flow diagnostics (`log show --predicate 'subsystem == "com.linxwell.tap"'`).
let authLog = Logger(subsystem: "com.linxwell.tap", category: "Auth")

/// Bridges Clerk auth into the app session — ports `SupabaseTokenProvider` + `useSignOut`.
///
/// Responsibilities:
/// 1. Configures + loads Clerk, registers a token getter that fetches a fresh
///    JWT (template: `supabase`) for every API request.
/// 2. Syncs Clerk `publicMetadata` (tenant_id / role / onboarding_complete or tap_onboarding_complete)
///    into `SessionStore`.
/// 3. Restores the guest session when signed out, and claims a pending guest
///    workspace when a guest signs in.
@MainActor
@Observable
final class AuthManager {
    private let session: SessionStore
    private(set) var isLoaded = false
    private(set) var isSigningOut = false

    init(session: SessionStore) {
        self.session = session
    }

    /// Signed-in user's primary email (empty for guests).
    var email: String {
        Clerk.shared.user?.primaryEmailAddress?.emailAddress ?? ""
    }

    /// Signed-in user's name (empty for guests).
    var fullName: String {
        [Clerk.shared.user?.firstName, Clerk.shared.user?.lastName].compactMap { $0?.nilIfBlank }.joined(separator: " ")
    }

    // MARK: - Startup

    func start() async {
        let key = Configuration.clerkPublishableKey
        guard !key.isEmpty else {
            print("[Auth] Missing ClerkPublishableKey in Info.plist — running signed-out.")
            session.restoreGuestFromKeychain()
            isLoaded = true
            return
        }

        Clerk.shared.configure(publishableKey: key)
        session.setClerkTokenProvider { @MainActor template in
            guard let clerkSession = Clerk.shared.session else {
                authLog.error("token: no active Clerk session")
                return nil
            }
            do {
                return try await clerkSession.getToken(.init(template: template))?.jwt
            } catch {
                authLog.error("token: getToken(\(template ?? "session", privacy: .public)) failed: \(String(describing: error), privacy: .public)")
                return nil
            }
        }

        do {
            try await Clerk.shared.load()
        } catch {
            authLog.error("Clerk load failed: \(String(describing: error), privacy: .public)")
        }
        authLog.notice("Clerk loaded: session=\(Clerk.shared.session != nil) user=\(Clerk.shared.user != nil)")
        await syncFromClerk()
        isLoaded = true
    }

    // MARK: - Metadata sync

    /// Reads the current Clerk user and updates the session store.
    func syncFromClerk() async {
        guard let user = Clerk.shared.user else {
            authLog.notice("syncFromClerk: no Clerk user (signed out)")
            if session.isSignedIn { session.clearSession() }
            session.restoreGuestFromKeychain()
            return
        }

        let meta = Self.metadata(user.publicMetadata)
        #if DEBUG
        authLog.notice(
            "publicMetadata: \(String(describing: user.publicMetadata), privacy: .public) → tenant=\(meta.tenantId != nil) role=\(meta.role?.rawValue ?? "nil", privacy: .public) onboardingComplete=\(meta.onboardingComplete)"
        )
        #endif
        let pendingGuestToken = session.guestToken ?? GuestSessionManager.getStoredToken()

        session.setSession(
            userId: user.id,
            tenantId: meta.tenantId,
            role: meta.role,
            onboardingComplete: meta.onboardingComplete
        )

        // Claim a pending guest workspace (fire-and-forget, like the RN provider).
        if let pendingGuestToken {
            Task {
                defer { GuestSessionManager.clearToken() }
                do {
                    if let jwt = try await Clerk.shared.session?.getToken(.init(template: "supabase"))?.jwt {
                        _ = try await GuestSessionManager.claimWorkspace(token: pendingGuestToken, clerkJwt: jwt)
                        // Claim may provision a tenant — refresh metadata.
                        await reloadUser()
                    }
                } catch {
                    print("[Auth] Failed to claim guest workspace: \(error)")
                }
            }
        }
    }

    /// Reloads the Clerk user (e.g. after onboarding sets metadata server-side) and re-syncs.
    func reloadUser() async {
        _ = try? await Clerk.shared.user?.reload()
        await syncFromClerk()
    }

    /// Polls Clerk until `onboarding_complete` flips to true (server sets it asynchronously).
    func waitForOnboardingComplete(attempts: Int = 8) async {
        for _ in 0..<attempts {
            await reloadUser()
            if session.onboardingComplete { return }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// Ensures the session created by a completed sign-in / sign-up is active, then syncs.
    func didCompleteAuth(createdSessionId: String?) async {
        authLog.notice("didCompleteAuth: createdSessionId=\(createdSessionId != nil) activeSession=\(Clerk.shared.session != nil)")
        if Clerk.shared.session == nil, let createdSessionId {
            do {
                try await Clerk.shared.setActive(sessionId: createdSessionId)
            } catch {
                authLog.error("setActive failed: \(String(describing: error), privacy: .public)")
            }
        }
        authLog.notice("didCompleteAuth: after activation session=\(Clerk.shared.session != nil) user=\(Clerk.shared.user != nil)")
        await syncFromClerk()
    }

    // MARK: - Social sign-in (Google, Apple)

    enum SocialAuthOutcome {
        /// Signed in (or signed up) and the session is active.
        case completed
        /// Signed in, but Clerk wants the new-device / second-factor email code.
        case needsVerification(SignIn)
        /// The user closed the Google / Apple sheet — not an error.
        case cancelled
    }

    enum SocialAuthError: LocalizedError {
        case additionalStepsRequired
        case missingAppleToken
        var errorDescription: String? {
            switch self {
            case .additionalStepsRequired: t("mobile.auth.signIn.errorAdditionalSteps")
            case .missingAppleToken: t("mobile.common.error")
            }
        }
    }

    /// "Continue with Google" — shared by sign-in and sign-up.
    ///
    /// Opens Google in a system web sheet and returns to `{bundleId}://callback`
    /// (Clerk's default redirect). Clerk turns a new Google account into a sign-up
    /// automatically, so the same call covers both screens.
    func continueWithGoogle() async throws -> SocialAuthOutcome {
        let result: TransferFlowResult
        do {
            result = try await SignIn.authenticateWithRedirect(strategy: .oauth(provider: .google))
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return .cancelled
        }
        return try await finishSocialAuth(result, provider: "google")
    }

    /// "Sign in with Apple" — native Apple sheet (Face ID / Touch ID, no browser).
    ///
    /// Apple's identity token is exchanged with Clerk; like Google, a new Apple ID
    /// becomes a sign-up automatically.
    func continueWithApple() async throws -> SocialAuthOutcome {
        let credential: ASAuthorizationAppleIDCredential
        do {
            credential = try await SignInWithAppleHelper.getAppleIdCredential()
        } catch let error as ASAuthorizationError where error.code == .canceled {
            return .cancelled
        }
        guard let tokenData = credential.identityToken,
              let idToken = String(data: tokenData, encoding: .utf8) else {
            throw SocialAuthError.missingAppleToken
        }
        let result = try await SignIn.authenticateWithIdToken(provider: .apple, idToken: idToken)
        return try await finishSocialAuth(result, provider: "apple")
    }

    /// Shared completion for Google and Apple: activate the session, or hand back
    /// the sign-in when Clerk needs the email-code verification step.
    private func finishSocialAuth(_ result: TransferFlowResult, provider: String) async throws -> SocialAuthOutcome {
        switch result {
        case .signIn(let signIn):
            authLog.notice("\(provider, privacy: .public) sign-in status=\(String(describing: signIn.status), privacy: .public)")
            switch signIn.status {
            case .complete:
                await didCompleteAuth(createdSessionId: signIn.createdSessionId)
                return .completed
            case .needsSecondFactor, .needsClientTrust:
                return .needsVerification(signIn)
            default:
                throw SocialAuthError.additionalStepsRequired
            }
        case .signUp(let signUp):
            authLog.notice("\(provider, privacy: .public) sign-up status=\(String(describing: signUp.status), privacy: .public)")
            guard signUp.status == .complete else { throw SocialAuthError.additionalStepsRequired }
            await didCompleteAuth(createdSessionId: signUp.createdSessionId)
            return .completed
        }
    }

    // MARK: - Sign out

    func signOut(push: PushNotificationManager? = nil, api: APIClient? = nil) async {
        guard !isSigningOut else { return }
        isSigningOut = true
        defer { isSigningOut = false }

        if let push, let api { await push.unregisterFromBackend(api: api) }
        session.clearSession()
        do {
            try await Clerk.shared.signOut()
        } catch {
            print("[Auth] Sign-out failed: \(error)")
        }
    }

    // MARK: - Helpers

    private struct Metadata {
        var tenantId: String?
        var role: AppRole?
        var onboardingComplete = false
    }

    private static func metadata(_ json: JSON?) -> Metadata {
        guard case .object(let dict)? = json else { return Metadata() }
        var result = Metadata()
        if case .string(let tenantId)? = dict["tenant_id"] { result.tenantId = tenantId }
        if case .string(let role)? = dict["role"] { result.role = AppRole(rawValue: role) }
        // Tap accounts store `tap_onboarding_complete`; older/shared accounts use `onboarding_complete`.
        // (RN only reads `onboarding_complete`, so it sends Tap-onboarded owners back to onboarding.)
        let flags = ["onboarding_complete", "tap_onboarding_complete"].compactMap { key -> Bool? in
            if case .bool(let value)? = dict[key] { return value }
            return nil
        }
        result.onboardingComplete = flags.contains(true)
        return result
    }

    /// Mirrors RN `extractClerkError`: longMessage → message → generic.
    static func message(for error: Error) -> String {
        if let apiError = error as? ClerkAPIError {
            return apiError.longMessage ?? apiError.message ?? t("mobile.common.error")
        }
        return error.localizedDescription
    }
}
