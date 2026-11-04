import SwiftUI

/// Onboarding flow — welcome → get started → setup.
/// Matches the React Native (onboarding) group.
struct OnboardingFlow: View {
    @Environment(SessionStore.self) private var session
    @State private var step: OnboardingStep = .welcome

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .welcome:
                    WelcomeView(onContinue: { step = .getStarted }, onSignIn: { step = .signIn })
                case .getStarted:
                    GetStartedView(onNext: { step = .setup })
                case .setup:
                    SetupView()
                case .signIn:
                    SignInView()
                }
            }
        }
    }
}

enum OnboardingStep {
    case welcome
    case getStarted
    case setup
    case signIn
}

// MARK: - Welcome

struct WelcomeView: View {
    let onContinue: () -> Void
    let onSignIn: () -> Void

    var body: some View {
        VStack(spacing: 32) {
            Spacer()

            Text("Linxwell Tap")
                .font(.app(32, weight: .bold))
                .foregroundStyle(Theme.brandBlue)

            Text("Manage your business from anywhere")
                .font(.app(16))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)

            Spacer()

            Button("Get Started") { onContinue() }
                .buttonStyle(PrimaryButtonStyle())

            Button("Already have an account? Sign in") { onSignIn() }
                .font(.app(14))
                .foregroundStyle(Theme.brandBlue)
        }
        .padding(24)
        .background(Theme.backgroundPrimary)
    }
}

// MARK: - Get Started

struct GetStartedView: View {
    let onNext: () -> Void
    @State private var email = ""
    @State private var businessName = ""
    @State private var description = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Tell us about your business")
                    .font(.app(24, weight: .bold))

                FormField(label: "Email", text: $email, contentType: .emailAddress)
                FormField(label: "Business name", text: $businessName)
                FormField(label: "Description", text: $description)

                Button("Continue") { onNext() }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(email.isEmpty || businessName.isEmpty)
            }
            .padding(24)
        }
        .background(Theme.backgroundPrimary)
    }
}

// MARK: - Setup

struct SetupView: View {
    @Environment(SessionStore.self) private var session
    @State private var selectedType: String?
    @State private var isProvisioning = false

    let businessTypes = [
        "Hair Salon", "Barber Shop", "Beauty Salon", "Nail Salon",
        "Spa", "Tattoo Studio", "Restaurant", "Cafe", "Bar", "Other"
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("What type of business?")
                    .font(.app(24, weight: .bold))

                LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 12) {
                    ForEach(businessTypes, id: \.self) { type in
                        Button {
                            selectedType = type
                        } label: {
                            Text(type)
                                .font(.app(14, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .padding(14)
                                .background(selectedType == type ? Theme.brandBlue : Theme.backgroundSecondary)
                                .foregroundStyle(selectedType == type ? .white : Theme.textPrimary)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }

                Button("Continue") {
                    Task { await provision() }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(selectedType == nil || isProvisioning)
            }
            .padding(24)
        }
        .background(Theme.backgroundPrimary)
    }

    private func provision() async {
        isProvisioning = true
        defer { isProvisioning = false }

        do {
            // Guest flow: create workspace
            let token = try await GuestSessionManager.createWorkspace()
            GuestSessionManager.storeToken(token)
            GuestSessionManager.setOnboarded(true)
            session.setGuestSession(token: token, workspaceId: nil)
            session.guestOnboardingComplete = true
        } catch {
            // TODO: Show error
            print("Provisioning failed: \(error)")
        }
    }
}
