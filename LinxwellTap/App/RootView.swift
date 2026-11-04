import SwiftUI

/// Root view — handles auth state routing.
///
/// Three states:
/// 1. Signed in + onboarded → TabShell
/// 2. Signed in but not onboarded → Onboarding
/// 3. Not signed in → Onboarding (guest or sign-in)
struct RootView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        Group {
            if !session.isHydrated {
                LoadingView()
            } else if session.isAuthenticated && session.onboardingComplete {
                TabShell()
            } else if session.isGuest && session.guestOnboardingComplete {
                TabShell()
            } else {
                OnboardingFlow()
            }
        }
        .task {
            await session.hydrate()
        }
    }
}

private struct LoadingView: View {
    var body: some View {
        VStack(spacing: 16) {
            Text("Linxwell Tap")
                .font(.title)
                .fontWeight(.bold)
                .foregroundStyle(Theme.brandBlue)
            ProgressView()
                .tint(Theme.brandBlue)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.backgroundPrimary)
    }
}
