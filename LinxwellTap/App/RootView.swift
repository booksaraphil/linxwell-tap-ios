import SwiftUI

/// Root view — ports the RN `(tabs)` / `(onboarding)` / `(auth)` layout guards.
///
/// - Clerk or session not loaded → splash
/// - Signed in + onboarding complete → TabShell
/// - Not signed in + guest who finished onboarding → TabShell
/// - Otherwise → onboarding (welcome / sign-in / setup)
struct RootView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AuthManager.self) private var auth
    @Environment(APIClient.self) private var api
    @Environment(FeatureManager.self) private var features
    @Environment(PermissionsManager.self) private var permissions
    @Environment(PageConfigStore.self) private var pageConfig
    @Environment(PushNotificationManager.self) private var push

    var body: some View {
        Group {
            if !auth.isLoaded || !session.isHydrated {
                LoadingView()
            } else if showTabs {
                TabShell()
                    .transition(.opacity)
            } else {
                OnboardingFlow()
                    .transition(.opacity)
            }
        }
        .animation(.default, value: showTabs)
        .task { await auth.start() }
        .task(id: session.tenantId) {
            // Tenant-scoped singletons: entitlements, permissions, push registration.
            guard session.hasTenant else {
                features.clear()
                return
            }
            await features.load(api: api)
            await permissions.load(session: session, supabase: nil)
            await push.requestPermissionAndRegister()
        }
        .task(id: "\(session.tenantId ?? "")|\(session.guestToken ?? "")|\(session.locationRevision)") {
            pageConfig.clear() // the page belongs to one location
            await pageConfig.load(api: api, session: session)
        }
        .onChange(of: push.deviceToken) { _, _ in
            guard session.hasTenant else { return }
            Task { await push.registerWithBackend(api: api) }
        }
    }

    private var showTabs: Bool {
        if session.isSignedIn { return session.onboardingComplete }
        return session.isGuest && session.guestOnboardingComplete
    }
}

private struct LoadingView: View {
    var body: some View {
        VStack(spacing: 16) {
            Text("Linxwell Tap")
                .font(.title.bold())
                .foregroundStyle(Theme.brandBlue)
            ProgressView()
                .tint(Theme.brandBlue)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.backgroundPrimary)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(t("mobile.common.loading"))
    }
}
