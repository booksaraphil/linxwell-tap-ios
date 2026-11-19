import SwiftUI

// MARK: - Profile root ((profile-stack)/profile.tsx)

struct TapProfileView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(AuthManager.self) private var auth
    @Environment(PushNotificationManager.self) private var push
    @Environment(PageConfigStore.self) private var pageConfig
    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL

    @State private var makeThingsRight = false
    @State private var currentLocationName: String?
    @State private var confirmSignOut = false
    @State private var confirmDeleteLocation = false
    @State private var confirmGuestReset = false
    @State private var showSignIn = false

    var body: some View {
        List {
            Section {
                profileRow("star", "tapMobile.profile.bookDemoTitle", "tapMobile.profile.bookDemoDesc") {
                    open("mailto:hello@linxwell.co.uk?subject=Book%20a%20Demo")
                }
                profileRow("eye", "tapMobile.profile.previewLandingTitle", "tapMobile.profile.previewLandingDesc") {
                    router.isPreviewPresented = true
                }
            }

            Section {
                NavigationLink(value: ProfileRoute.design) { linkLabel("paintpalette", "tapMobile.profile.customiseLandingTitle") }
                NavigationLink(value: ProfileRoute.wifi) { linkLabel("wifi", "tapMobile.profile.offerWifiTitle") }
                NavigationLink(value: ProfileRoute.reviews) { linkLabel("star", "tapMobile.profile.googleReviewTitle") }
                NavigationLink(value: ProfileRoute.experienceLinks) { linkLabel("link", "tapMobile.profile.customLinksTitle") }
                HStack {
                    linkLabel("gamecontroller", "tapMobile.profile.gamesTitle")
                    Spacer()
                    comingSoonBadge
                }
                .foregroundStyle(.secondary)
                Toggle(isOn: Binding(get: { makeThingsRight }, set: { value in Task { await setMakeThingsRight(value) } })) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t("tapMobile.profile.makeThingsRightTitle"))
                            Text(t("tapMobile.profile.makeThingsRightDesc")).font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "bubble.left.and.exclamationmark.bubble.right") }
                }
            } header: {
                Text(t("tapMobile.profile.sectionCustomerExperience"))
            } footer: {
                Text(t("tapMobile.profile.configureCustomersHint"))
            }

            Section(t("tapMobile.profile.sectionBusiness")) {
                HStack {
                    Label(currentLocationName ?? t("tapMobile.profile.myBusinessTitle"), systemImage: "storefront")
                    Spacer()
                    if !session.isGuest {
                        Button { router.profilePath.append(.locations) } label: { Image(systemName: "plus.circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(t("tapMobile.profile.addAnotherLocation"))
                    }
                }
                NavigationLink(value: ProfileRoute.team) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.isGuest ? "Team" : t("tapMobile.profile.manageTeamTitle"))
                            if session.isGuest {
                                Text("Sign up to invite your team").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } icon: { Image(systemName: "person.2") }
                }
                Button { router.selectedTab = .loyalty } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t("tapMobile.profile.loyaltyCardTitle")).foregroundStyle(.primary)
                            Text(t("tapMobile.profile.loyaltyCardSubtitle")).font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "gift") }
                }
            }

            Section {
                // iOS sets per-app language in Settings rather than an in-app picker.
                Button { open(UIApplication.openSettingsURLString) } label: {
                    LabeledContent {
                        Text(Locale.current.localizedString(forIdentifier: Bundle.main.preferredLocalizations.first ?? "en") ?? "")
                    } label: {
                        Label("Language", systemImage: "globe")
                    }
                }
                .foregroundStyle(.primary)
            }

            Section(t("tapMobile.profile.sectionGeneral")) {
                HStack {
                    linkLabel("bell", "tapMobile.profile.notificationsTitle")
                    Spacer()
                    comingSoonBadge
                }
                .foregroundStyle(.secondary)
                NavigationLink(value: ProfileRoute.settings) { Label(t("mobile.drawerNav.settings"), systemImage: "gearshape") }
                NavigationLink(value: ProfileRoute.support) { Label(t("mobile.drawerNav.support"), systemImage: "lifepreserver") }
                Button { open("mailto:hello@linxwell.co.uk") } label: { linkLabel("envelope", "tapMobile.profile.contactUsTitle") }
                    .foregroundStyle(.primary)
                Button { open("mailto:support@linxwell.co.uk?subject=Bug%20Report") } label: { linkLabel("ladybug", "tapMobile.profile.reportBugTitle") }
                    .foregroundStyle(.primary)
            }

            Section {
                if session.isGuest {
                    Button { showSignIn = true } label: {
                        Label("Sign In", systemImage: "person.crop.circle.badge.checkmark")
                    }
                } else {
                    Button { confirmSignOut = true } label: {
                        Label(t("tapMobile.profile.logOutTitle"), systemImage: "rectangle.portrait.and.arrow.right")
                    }
                    .foregroundStyle(.primary)
                    .disabled(auth.isSigningOut)
                    Button(role: .destructive) { confirmDeleteLocation = true } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t("tapMobile.profile.deleteLocationTitle"))
                                Text(t("tapMobile.profile.deleteLocationDesc")).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: "mappin.slash") }
                    }
                }
                deleteEverythingButton
            }
        }
        .navigationTitle(t("tapMobile.profile.headerTitle"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                LocationSwitcherMenu {
                    await pageConfig.load(api: api, session: session, force: true)
                    await loadLocationName()
                }
            }
        }
        .onChange(of: pageConfig.experience?.settings?["makeThingsRight"]?.boolValue, initial: true) { _, value in
            makeThingsRight = value ?? false
        }
        .task(id: session.tenantId) { await loadLocationName() }
        .confirmationDialog(t("tapMobile.profile.signOutTitle"), isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button(t("tapMobile.profile.signOutConfirm"), role: .destructive) {
                Task { await auth.signOut(push: push, api: api) }
            }
            Button(t("tapMobile.profile.signOutCancel"), role: .cancel) {}
        } message: { Text(t("tapMobile.profile.signOutMessage")) }
        .confirmationDialog(t("tapMobile.profile.deleteLocationAlertTitle"), isPresented: $confirmDeleteLocation, titleVisibility: .visible) {
            Button(t("tapMobile.profile.deleteLocationRequestDeletion"), role: .destructive) {
                open("mailto:hello@linxwell.co.uk?subject=Delete%20Location%20Request&body=Please%20delete%20my%20location.%20Email%3A%20\(auth.email.queryEncoded)")
            }
            Button(t("tapMobile.profile.deleteLocationCancel"), role: .cancel) {}
        } message: { Text(t("tapMobile.profile.deleteLocationAlertBody")) }
        .confirmationDialog("Start over?", isPresented: $confirmGuestReset, titleVisibility: .visible) {
            Button("Delete Everything", role: .destructive) { resetGuest() }
        } message: {
            Text("This removes your draft workspace from this device and returns you to the start.")
        }
        .sheet(isPresented: $showSignIn) { GuestSignInSheet() }
    }

    /// Signed-in users go to the deletion-request screen; guests can wipe their local draft.
    /// (The RN app's version of this button only signs out, despite its "delete everything" copy.)
    @ViewBuilder
    private var deleteEverythingButton: some View {
        if session.isGuest {
            Button(role: .destructive) { confirmGuestReset = true } label: {
                Label("Delete account and all locations", systemImage: "exclamationmark.triangle")
            }
        } else {
            NavigationLink(value: ProfileRoute.deleteAccount) {
                Label("Delete account and all locations", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
        }
    }

    private var comingSoonBadge: some View {
        Text(t("mobile.common.comingSoon"))
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
    }

    private func linkLabel(_ icon: String, _ key: String) -> some View {
        Label(t(key), systemImage: icon)
    }

    private func profileRow(_ icon: String, _ title: String, _ desc: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconTile(systemImage: icon, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t(title)).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                    Text(t(desc)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
            }
        }
    }

    private func open(_ string: String) {
        if let url = URL(string: string) { openURL(url) }
    }

    private func loadLocationName() async {
        guard session.hasTenant else { currentLocationName = nil; return }
        currentLocationName = (try? await api.fetchLocations())?.first(where: \.isCurrent)?.name
    }

    /// Saves `settings.makeThingsRight`, merging with existing settings; reverts on failure.
    private func setMakeThingsRight(_ value: Bool) async {
        makeThingsRight = value
        var settings = pageConfig.experience?.settings?.objectValue ?? [:]
        settings["makeThingsRight"] = .bool(value)
        do {
            try await pageConfig.update(PageConfigUpdate(settings: .object(settings)), api: api, session: session)
        } catch {
            makeThingsRight = !value
        }
    }

    private func resetGuest() {
        GuestSessionManager.clearToken()
        GuestSessionManager.setOnboarded(false)
        pageConfig.clear()
        session.clearGuestSession()
    }
}

/// Sign-in / sign-up presented from inside the tabs (guest → account).
struct GuestSignInSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session
    @State private var showSignUp = false

    var body: some View {
        NavigationStack {
            Group {
                if showSignUp {
                    SignUpView(onSignIn: { showSignUp = false }, onContinueAsGuest: { dismiss() })
                } else {
                    SignInView(onSignUp: { showSignUp = true }, onContinueAsGuest: { dismiss() })
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("mobile.common.close")) { dismiss() } }
            }
        }
        .onChange(of: session.isSignedIn) { _, signedIn in if signedIn { dismiss() } }
    }
}

// MARK: - Settings (src/screens/settings/SettingsScreen.tsx)

struct SettingsView: View {
    @Environment(APIClient.self) private var api
    @Environment(FeatureManager.self) private var features
    @Environment(\.openURL) private var openURL

    @State private var isOpeningBilling = false
    @State private var errorMessage: String?

    private struct URLResponse: Decodable { let url: String? }

    private var isActive: Bool { features.subscriptionStatus == .active || features.subscriptionStatus == .trialing }

    private var billingDescription: String {
        if isActive {
            return features.isTrialing
                ? t("mobile.settings.billing.descriptionTrial", default: "Free trial active")
                : t("mobile.settings.billing.descriptionActive", default: "Tap subscription active")
        }
        return t("mobile.settings.billing.description")
    }

    var body: some View {
        List {
            Section {
                Text(t("mobile.settings.subtitle")).foregroundStyle(.secondary).listRowBackground(Color.clear)
            }
            Section(t("mobile.settings.section.yourBusiness")) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t("mobile.settings.venue.title"))
                        Text(t("mobile.settings.venue.description")).font(.caption)
                    }
                    Spacer()
                    Text(t("mobile.common.comingSoon")).font(.caption2)
                }
                .foregroundStyle(.secondary)
            }
            Section(t("mobile.settings.section.account")) {
                Button { Task { await openBilling() } } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t("mobile.settings.billing.title")).foregroundStyle(.primary)
                            Text(billingDescription).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if isOpeningBilling { ProgressView() }
                        else { Image(systemName: "arrow.up.forward.square").foregroundStyle(.tertiary) }
                    }
                }
                .disabled(isOpeningBilling)
                NavigationLink(value: ProfileRoute.deleteAccount) {
                    Text(t("tapMobile.deleteAccount.headerTitle")).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(t("mobile.settings.title"))
        .errorAlert($errorMessage)
    }

    /// Opens Stripe Checkout (no subscription) or the billing portal (active), like `useTapSubscription`.
    private func openBilling() async {
        isOpeningBilling = true
        defer { isOpeningBilling = false }
        let path = isActive ? "/api/billing/create-portal-session" : "/api/billing/create-checkout-session"
        do {
            let response: URLResponse = try await api.post(path)
            if let string = response.url, let url = URL(string: string) { openURL(url) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Delete account (settings/delete-account.tsx)

/// Matches the RN app: confirm by typing your email, then send a deletion request email.
struct DeleteAccountView: View {
    @Environment(AuthManager.self) private var auth
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var confirmEmail = ""

    private var emailsMatch: Bool {
        !auth.email.isEmpty && confirmEmail.trimmed.lowercased() == auth.email.lowercased()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.red)
                    .frame(width: 56, height: 56)
                    .background(Color.red.opacity(0.1), in: Circle())
                    .accessibilityHidden(true)
                Text(t("tapMobile.deleteAccount.title")).font(.title2.bold()).multilineTextAlignment(.center)
                Text(t("tapMobile.deleteAccount.body")).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Text(t("tapMobile.deleteAccount.warning"))
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 8) {
                    Text(t("tapMobile.deleteAccount.confirmPrompt", ["email": auth.email])).font(.subheadline)
                    TextField("you@example.com", text: $confirmEmail)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(emailsMatch ? Color.red : Color(uiColor: .separator)))
                }

                Button {
                    let body = "Please delete my account and all locations. Email: \(auth.email)".queryEncoded
                    if let url = URL(string: "mailto:hello@linxwell.co.uk?subject=Delete%20Account%20Request&body=\(body)") {
                        openURL(url)
                    }
                } label: {
                    Text(t("tapMobile.deleteAccount.button"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .foregroundStyle(emailsMatch ? .white : .secondary)
                        .background(emailsMatch ? Color.red : Color(uiColor: .systemGray5), in: RoundedRectangle(cornerRadius: 12))
                }
                .disabled(!emailsMatch)

                Button(t("mobile.common.cancel")) { dismiss() }
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(t("tapMobile.deleteAccount.headerTitle"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
