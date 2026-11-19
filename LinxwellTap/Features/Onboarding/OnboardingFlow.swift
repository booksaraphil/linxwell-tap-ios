import SwiftUI

/// Onboarding flow — ports the RN `(onboarding)` group plus auth entry points.
///
/// welcome → get-started (email, name, description) → setup (type → name) → tabs
/// Sign-in / sign-up are pushed onto the same stack.
struct OnboardingFlow: View {
    @Environment(SessionStore.self) private var session
    @State private var path: [OnboardingRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            WelcomeView(
                onGetStarted: { path.append(.getStarted) },
                onSignIn: { path.append(.signIn) }
            )
            .navigationDestination(for: OnboardingRoute.self) { route in
                switch route {
                case .getStarted:
                    GetStartedView { draft in path.append(.setup(draft)) }
                case .setup(let draft):
                    SetupView(draft: draft, onSignIn: { path.append(.signIn) })
                case .signIn:
                    SignInView(
                        onSignUp: { replaceTop(with: .signUp) },
                        onContinueAsGuest: { path.removeAll() }
                    )
                case .signUp:
                    SignUpView(
                        onSignIn: { replaceTop(with: .signIn) },
                        onContinueAsGuest: { path.removeAll() }
                    )
                }
            }
        }
        // A signed-in user without onboarding lands back at the start of setup.
        .onChange(of: session.isSignedIn) { _, signedIn in
            if signedIn && !session.onboardingComplete {
                path = [.setup(OnboardingDraft())]
            }
        }
    }

    private func replaceTop(with route: OnboardingRoute) {
        if !path.isEmpty { path.removeLast() }
        path.append(route)
    }
}

enum OnboardingRoute: Hashable {
    case getStarted
    case setup(OnboardingDraft)
    case signIn
    case signUp
}

/// Data collected on get-started and passed to setup (RN passes these as route params).
struct OnboardingDraft: Hashable {
    var email = ""
    var businessName = ""
    var spaceDescription = ""
}

// MARK: - Welcome (index.tsx)

struct WelcomeView: View {
    let onGetStarted: () -> Void
    let onSignIn: () -> Void

    private let features: [(icon: String, color: Color, title: String, desc: String)] = [
        ("star.circle.fill", Color(hex: 0xE8607A), "tapMobile.welcome.loyaltyTitle", "tapMobile.welcome.loyaltyDesc"),
        ("list.bullet.rectangle.fill", Color(hex: 0xE8943C), "tapMobile.welcome.menusTitle", "tapMobile.welcome.menusDesc"),
        ("bubble.left.and.text.bubble.right.fill", Color(hex: 0x5B8DEF), "tapMobile.welcome.feedbackTitle", "tapMobile.welcome.feedbackDesc"),
        ("wifi", Color(hex: 0x34C759), "tapMobile.welcome.wifiTitle", "tapMobile.welcome.wifiDesc"),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Text(t("tapMobile.welcome.heroTitle"))
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 12)
                Text(t("tapMobile.welcome.heroSubtitle"))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 28)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(features, id: \.title) { feature in
                        VStack(alignment: .leading, spacing: 4) {
                            IconTile(systemImage: feature.icon, color: feature.color, size: 40, filled: true)
                                .padding(.bottom, 8)
                            Text(t(feature.title))
                                .font(.subheadline.bold())
                            Text(t(feature.desc))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
                        .padding(16)
                        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.bottom, 24)

                Link(destination: URL(string: "https://linxwell.app/demo")!) {
                    Label(t("tapMobile.welcome.bookDemo"), systemImage: "calendar")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color(uiColor: .secondarySystemBackground), in: Capsule())
                }
                .padding(.bottom, 28)

                Button(action: onGetStarted) {
                    Text(t("tapMobile.welcome.getStarted"))
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(Theme.onboardingOrange, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.white)
                }
                .padding(.bottom, 12)

                Button(action: onSignIn) {
                    Text(t("tapMobile.welcome.signIn"))
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.onboardingOrange, lineWidth: 2))
                        .foregroundStyle(Theme.onboardingOrange)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 40)
            .padding(.bottom, 20)
        }
        .background(Color(uiColor: .systemBackground))
        .toolbar(.hidden, for: .navigationBar)
    }
}

// MARK: - Get Started (get-started.tsx)

struct GetStartedView: View {
    let onContinue: (OnboardingDraft) -> Void
    @State private var draft = OnboardingDraft()

    private var canContinue: Bool {
        draft.email.nilIfBlank != nil && draft.businessName.nilIfBlank != nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(t("tapMobile.getStarted.title"))
                    .font(.largeTitle.bold())
                Text(t("tapMobile.getStarted.subtitle"))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 12)

                TextField(t("tapMobile.getStarted.emailPlaceholder"), text: $draft.email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onboardingFieldStyle()

                TextField(t("tapMobile.getStarted.businessNamePlaceholder"), text: $draft.businessName)
                    .textContentType(.organizationName)
                    .onboardingFieldStyle()
                    .padding(.bottom, 8)

                Text(t("tapMobile.getStarted.describeTitle")).font(.headline)
                Text(t("tapMobile.getStarted.describeSubtitle"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                TextField(t("tapMobile.getStarted.describePlaceholder"), text: $draft.spaceDescription, axis: .vertical)
                    .lineLimit(5, reservesSpace: true)
                    .onboardingFieldStyle()
                    .padding(.bottom, 12)

                Button {
                    onContinue(OnboardingDraft(
                        email: draft.email.trimmed,
                        businessName: draft.businessName.trimmed,
                        spaceDescription: draft.spaceDescription.trimmed
                    ))
                } label: {
                    Text(t("tapMobile.getStarted.startExploring"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(canContinue ? Theme.onboardingOrange : Color(uiColor: .systemGray5), in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(canContinue ? .white : .secondary)
                }
                .disabled(!canContinue)

                Text(t("tapMobile.getStarted.footerNote"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension View {
    func onboardingFieldStyle() -> some View {
        padding(16)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Setup (setup.tsx)

struct SetupView: View {
    let draft: OnboardingDraft
    let onSignIn: () -> Void

    @Environment(SessionStore.self) private var session
    @Environment(AuthManager.self) private var auth
    @Environment(APIClient.self) private var api

    @State private var step = 1
    @State private var selectedType: String?
    @State private var customType = ""
    @State private var businessName = ""
    @State private var isSubmitting = false
    @State private var error: String?
    @FocusState private var nameFocused: Bool

    static let businessTypes: [(key: String, emoji: String)] = [
        ("salon", "💇"), ("barbershop", "💈"), ("spa", "🧖"), ("nails", "💅"),
        ("clinic", "🏥"), ("restaurant", "🍽️"), ("cafe", "☕"), ("bar", "🍸"),
        ("pub", "🍺"), ("gym", "💪"), ("studio", "🧘"), ("hotel", "🏨"),
        ("shop", "🛍️"), ("retail", "🏪"), ("other", "✨"),
    ]

    private var resolvedType: String? {
        selectedType == "other" ? (customType.nilIfBlank ?? "other") : selectedType
    }

    var body: some View {
        ScrollView {
            if step == 1 { typeStep } else { nameStep }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if businessName.isEmpty { businessName = draft.businessName } }
    }

    // Step 1 — business type grid
    private var typeStep: some View {
        VStack(spacing: 8) {
            Text(t("tapAuth.onboarding.type.title", default: "What type of business do you run?"))
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text(t("tapAuth.onboarding.type.subtitle", default: "This helps us tailor your experience"))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.bottom, 24)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
                ForEach(Self.businessTypes, id: \.key) { type in
                    let isSelected = selectedType == type.key
                    Button {
                        selectedType = type.key
                        error = nil
                        if type.key != "other" { advance() }
                    } label: {
                        VStack(spacing: 4) {
                            Text(type.emoji).font(.title)
                            Text(label(for: type.key))
                                .font(.caption.weight(isSelected ? .bold : .medium))
                                .foregroundStyle(isSelected ? Theme.brandBlue : .secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, minHeight: 80)
                        .background(isSelected ? Theme.brandBlue.opacity(0.12) : Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isSelected ? Theme.brandBlue : Color(uiColor: .separator)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label(for: type.key))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            if selectedType == "other" {
                VStack(spacing: 12) {
                    TextField("Enter your business type", text: $customType)
                        .padding(12)
                        .background(Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 10))
                        .submitLabel(.next)
                        .onSubmit { if customType.nilIfBlank != nil { advance() } }
                    Button("Next") { advance() }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(customType.nilIfBlank == nil)
                }
                .padding(.top, 24)
            }
        }
        .padding(24)
    }

    // Step 2 — business name + submit
    private var nameStep: some View {
        VStack(spacing: 16) {
            Text(t("tapAuth.onboarding.name.title", default: "What's your business called?"))
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text(t("tapAuth.onboarding.name.subtitle", default: "You can change this later"))
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Text(Self.businessTypes.first { $0.key == selectedType }?.emoji ?? "✨")
                    Text(selectedType == "other" ? customType : label(for: selectedType ?? ""))
                        .font(.subheadline.weight(.medium))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Theme.backgroundSecondary, in: Capsule())
                Button("Change") { step = 1 }
                    .font(.caption.bold())
            }
            .padding(.bottom, 8)

            TextField("e.g. Joe's Barbershop", text: $businessName)
                .textContentType(.organizationName)
                .padding(12)
                .background(Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 10))
                .focused($nameFocused)
                .submitLabel(.go)
                .onSubmit { Task { await handleContinue() } }

            if let error { InlineErrorBanner(message: error) }

            Button {
                Task { await handleContinue() }
            } label: {
                if isSubmitting { ProgressView().tint(.white) } else { Text("Continue") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isSubmitting)

            if !session.isSignedIn {
                Button(action: onSignIn) {
                    Text("Already have an account? ") + Text("Sign in").bold().foregroundColor(Theme.brandBlue)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 8)
            }
        }
        .padding(24)
        .onAppear { nameFocused = true }
    }

    private func label(for key: String) -> String {
        t("tapAuth.onboarding.type.\(key)", default: key.capitalizedFirst)
    }

    private func advance() {
        withAnimation { step = 2 }
    }

    // MARK: - Submit

    private func handleContinue() async {
        guard !isSubmitting else { return }
        isSubmitting = true
        error = nil
        defer { isSubmitting = false }

        do {
            if session.isSignedIn {
                // Authenticated path: provision + onboarding, then wait for Clerk metadata.
                let body = ProvisionBody(businessName: businessName.nilIfBlank, businessType: resolvedType)
                try await api.send("/api/provision", method: .post, body: body)
                try await api.send("/api/onboarding", method: .post, body: body)
                await auth.waitForOnboardingComplete()
            } else {
                try await provisionGuest()
            }
        } catch {
            print("[Onboarding] Error: \(error)")
            self.error = "Something went wrong. Please try again."
        }
    }

    private func provisionGuest() async throws {
        var token: String
        if let stored = GuestSessionManager.getStoredToken() {
            token = stored
        } else {
            token = try await GuestSessionManager.createWorkspace()
            GuestSessionManager.storeToken(token)
        }
        session.setGuestSession(token: token, workspaceId: nil)

        do {
            try await GuestSessionManager.updateSession(token: token, update: brandingUpdate())
        } catch {
            // Stale/expired token — clear and create a fresh workspace.
            GuestSessionManager.clearToken()
            token = try await GuestSessionManager.createWorkspace()
            GuestSessionManager.storeToken(token)
            session.setGuestSession(token: token, workspaceId: nil)
            try await GuestSessionManager.updateSession(token: token, update: brandingUpdate())
        }

        GuestSessionManager.setOnboarded(true)
        session.setGuestOnboardingComplete(true)
    }

    private func brandingUpdate() -> GuestSessionUpdate {
        var branding: [String: JSONValue] = [
            "businessName": .string(businessName.nilIfBlank ?? resolvedType ?? "My Business"),
        ]
        if let resolvedType { branding["businessType"] = .string(resolvedType) }
        if let email = draft.email.nilIfBlank { branding["email"] = .string(email) }
        if let description = draft.spaceDescription.nilIfBlank { branding["spaceDescription"] = .string(description) }
        return GuestSessionUpdate(draftBranding: .object(branding))
    }
}

private struct ProvisionBody: Encodable {
    let businessName: String?
    let businessType: String?
}
