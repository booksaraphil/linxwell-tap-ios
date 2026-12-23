import SwiftUI

// MARK: - Wi-Fi ((profile-stack)/wifi.tsx)

struct WifiSettingsView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(PageConfigStore.self) private var store

    private enum Field { case ssid, password }

    @State private var form = WifiDetails()
    /// What customers currently get.
    @State private var baseline: WifiDetails?
    @State private var tester = WifiTester()
    @State private var showHowItWorks = false
    @State private var isSaving = false
    @State private var notice: String?
    @State private var errorMessage: String?
    @FocusState private var focus: Field?

    private var existing: PageConfigAction? { store.action(ofType: "wifi") }

    var body: some View {
        Form {
            Section { header }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

            Section {
                field(t("tapMobile.wifi.ssidLabel"), prompt: t("tapMobile.wifi.ssidPlaceholder"), text: $form.ssid, focus: .ssid)
                if form.security != .open {
                    field(t("tapMobile.wifi.passwordLabel"), prompt: passwordPrompt, text: $form.password, focus: .password)
                }
                Picker(t("tapMobile.wifi.securityTypeLabel", default: "Security Type"), selection: $form.security) {
                    ForEach(WifiDetails.Security.allCases) { Text(label(for: $0)).tag($0) }
                }
                .tint(Theme.brandBlue)
            } header: {
                Text(t("tapMobile.wifi.credentialsTitle", default: "WiFi Credentials"))
                    .font(.headline)
                    .textCase(nil)
            }

            Section { testCard }

            Section {
                toggle("tapMobile.wifi.showOnPageTitle", "tapMobile.wifi.showOnPageSub", isOn: $form.enabled)
                toggle("tapMobile.wifi.hiddenNetworkTitle", "tapMobile.wifi.hiddenNetworkSub", isOn: $form.hidden)
            }

            Section {
                Button { Task { await save() } } label: {
                    Group {
                        if isSaving { ProgressView() } else {
                            Text(t("tapMobile.wifi.saveInformation", default: "Save WiFi Information")).fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .disabled(isSaving || tester.isRunning || baseline == nil || form == baseline)
                .accessibilityLabel(t(isSaving ? "tapMobile.wifi.savingA11y" : "tapMobile.wifi.saveA11y"))
            }
        }
        .tint(Theme.brandBlue)
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showHowItWorks = true } label: { Image(systemName: "info.circle") }
                    .accessibilityLabel(t("tapMobile.wifi.howItWorksA11y"))
            }
        }
        .sheet(isPresented: $showHowItWorks) {
            HowItWorksSheet(titleKey: "tapMobile.wifi.modalTitle", subtitleKey: "tapMobile.wifi.modalSubtitle",
                            stepPrefix: "tapMobile.wifi.step", icons: ["wifi", "wave.3.right", "gearshape", "list.bullet", "lifepreserver"])
        }
        .overlay { if store.response == nil { ProgressView().controlSize(.large) } }
        .task(id: store.experience?.id) { await load() }
        .onChange(of: form) { _, _ in tester.reset() }
        .tracksUnsavedEdits(baseline != nil && form != baseline)
        .alert(t("tapMobile.wifi.savedTitle"), isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(t("mobile.common.done"), role: .cancel) {}
        } message: { Text(notice ?? "") }
        .errorAlert($errorMessage)
    }

    // MARK: Parts

    private var header: some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(Theme.brandBlue)
                .accessibilityHidden(true)
            Text(t("tapMobile.profile.offerWifiTitle"))
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(t("tapMobile.wifi.intro", default: "Customers who tap your QR code can instantly connect to your Wi-Fi."))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
    }

    private var passwordPrompt: String {
        // The saved password can't always be read back; blank keeps it.
        baseline?.ssid.isEmpty == false && baseline?.security != .open
            ? t("tapMobile.wifi.keepExistingPasswordHint") : t("tapMobile.wifi.passwordPlaceholder")
    }

    private func field(_ title: String, prompt: String, text: Binding<String>, focus field: Field) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(title, text: text, prompt: Text(prompt))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .focused($focus, equals: field)
                .submitLabel(.done)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { focus = field }
    }

    private func toggle(_ title: String, _ subtitle: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(t(title))
                Text(t(subtitle)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .tint(.green)
    }

    private func label(for security: WifiDetails.Security) -> String {
        switch security {
        case .wpa2: "WPA2"
        case .wpa3: "WPA3"
        case .open: t("tapMobile.wifi.securityOpen", default: "Open (no password)")
        }
    }

    private var testCard: some View {
        VStack(spacing: 14) {
            switch tester.state {
            case .joining:
                progress(t("tapMobile.wifi.testJoining", default: "Testing your Wi-Fi details..."))
            case .checking:
                progress(t("tapMobile.wifi.testChecking", default: "Checking the connection..."))
            case .idle, .finished:
                Button { Task { await test() } } label: {
                    Text(t("tapMobile.wifi.testButton", default: "Test Wi-Fi Connection"))
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderless)
                .disabled(isSaving)
            }
            if case .finished(let outcome) = tester.state { result(outcome) }
            Text(t("tapMobile.wifi.testHint", default: "Run this test at your venue with Wi-Fi turned on, in range of your network."))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
    }

    private func progress(_ text: String) -> some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func result(_ outcome: WifiTester.Outcome) -> some View {
        let passed = outcome == .success || outcome == .alreadyConnected
        let color: Color = passed ? .green : .orange
        let text = message(for: outcome)
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: passed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(text.title).font(.headline)
                Text(text.body).font(.subheadline).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }

    private func message(for outcome: WifiTester.Outcome) -> (title: String, body: String) {
        switch outcome {
        case .success:
            (t("tapMobile.wifi.testSuccessTitle", default: "Success"),
             t("tapMobile.wifi.testSuccessBody", default: "Your phone joined the network with these details and is still connected. Customers can use them too."))
        case .alreadyConnected:
            (t("tapMobile.wifi.testAlreadyTitle", default: "Network name is correct"),
             t("tapMobile.wifi.testAlreadyBody", default: "You're already connected to this network, so the password can't be checked. To fully test it, use a phone that has never joined this network, or forget the network in Settings > Wi-Fi and test again."))
        case .notJoined:
            (t("tapMobile.wifi.testFailedTitle", default: "Couldn't connect"),
             t("tapMobile.wifi.testFailedBody", default: "Your phone didn't join the network. Check the name, password and security type, and that you're in range."))
        case .wrongPasswordFormat:
            (t("tapMobile.wifi.testPasswordTitle", default: "Password not accepted"), problemText(.passwordLength))
        case .unavailable:
            (t("tapMobile.wifi.testUnavailableTitle", default: "Test didn't run"),
             t("tapMobile.wifi.testUnavailableBody", default: "Your phone couldn't start the test. Check that Wi-Fi is turned on and try again."))
        }
    }

    private func problemText(_ problem: WifiDetails.Problem) -> String {
        switch problem {
        case .nameMissing: t("tapMobile.wifi.errorSsidRequired")
        case .nameTooLong: t("tapMobile.wifi.errorSsidLength", default: "Network names can be at most 32 characters.")
        case .passwordMissing: t("tapMobile.wifi.errorPasswordRequired", default: "Enter the Wi-Fi password.")
        case .passwordLength: t("tapMobile.wifi.errorPasswordLength", default: "WPA2 passwords have at least 8 characters.")
        }
    }

    // MARK: Actions

    private func load() async {
        guard store.response != nil else { return }
        guard let action = existing else {
            form = WifiDetails()
            baseline = form
            return
        }
        apply(WifiDetails.load(action, customers: nil, isGuest: session.isGuest))
        // The page config leaves the password out, so read what customers are given.
        guard !session.isGuest, action.isEnabled, let id = store.experience?.id else { return }
        let shown = form
        guard let customers: SavedWifi = try? await api.getRaw("/api/wifi-credentials?exp=\(id.queryEncoded)"),
              !Task.isCancelled, !isSaving else { return }
        let loaded = WifiDetails.load(action, customers: customers, isGuest: false)
        if form == shown { apply(loaded) } else { baseline = loaded.live }
    }

    private func apply(_ loaded: (form: WifiDetails, live: WifiDetails)) {
        form = loaded.form
        baseline = loaded.live
    }

    private func test() async {
        focus = nil
        if let problem = form.problem {
            errorMessage = problemText(problem)
            return
        }
        await tester.test(form)
    }

    private func save() async {
        focus = nil
        if let problem = form.problem(saving: existing == nil ? nil : baseline) {
            errorMessage = problemText(problem)
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            try await store.saveWifi(form, wasOpen: baseline?.security == .open, api: api, session: session)
            form.ssid = form.ssid.trimmed
            baseline = form
            notice = t("tapMobile.wifi.savedBody")
        } catch {
            errorMessage = PageSaveError.message(for: error, otherwise: "tapMobile.wifi.errorSaveBody")
        }
    }
}
