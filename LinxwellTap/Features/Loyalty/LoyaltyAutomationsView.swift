import SwiftUI

private func text(_ key: String, _ english: String) -> String { t("tapMobile.automations.\(key)", default: english) }

private var setARewardFirst: String { text("setRewardFirst", "Set a reward first") }

/// The server's own sentence ("Set a reward first…") when it gave one.
private func message(for error: Error, otherwise key: String) -> String {
    if case APIError.httpError(_, _, let message?, _) = error { return message }
    return t(key)
}

/// For a page that belongs to a Linxwell salon.
private struct ManagedByLinxwellNote: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text("managedTitle", "Linxwell sends these for your salon")).font(.subheadline.weight(.semibold))
            Text(text("managedBody", "Your loyalty members are part of your Linxwell client list, so Linxwell sends their welcome, birthday, win-back and review messages. Change them in Linxwell, under automatic messages."))
                .font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - List

struct LoyaltyAutomationsView: View {
    @Environment(APIClient.self) private var api

    @State private var page: LoyaltyAutomations?
    /// Switches waiting for the server's answer.
    @State private var switching: Set<AutomationType> = []
    @State private var loadError: String?
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                Text(t("tapMobile.automations.subtitle")).font(.subheadline).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            Section {
                NavigationLink(value: LoyaltyRoute.campaigns) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(t("tapMobile.automations.campaignsTitle")).font(.subheadline.weight(.medium))
                            Text("BETA").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 4))
                        }
                        Text(t("tapMobile.automations.campaignsDesc")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let page {
                if page.managedByLinxwell == true {
                    Section { ManagedByLinxwellNote() }
                } else {
                    Section {
                        ForEach(AutomationType.allCases, id: \.self) { row($0, page) }
                    } footer: {
                        Text(text("sendingHours", "Sent 10:00 to 19:00, in English. Each customer gets at most one email from you every 14 days."))
                    }
                }
            }
        }
        .navigationTitle(t("tapMobile.automations.headerTitle"))
        .loadState(isLoading: page == nil && loadError == nil, hasContent: page != nil, error: loadError) { await load() }
        .refreshable { await load() }
        .task { await load() }
        .errorAlert($errorMessage)
    }

    private func row(_ type: AutomationType, _ page: LoyaltyAutomations) -> some View {
        HStack(spacing: 12) {
            NavigationLink(value: LoyaltyRoute.automationDetail(type: type)) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t(type.titleKey)).font(.subheadline.weight(.medium))
                        Text(t(type.subtitleKey)).font(.caption).foregroundStyle(.secondary)
                        if page.needsReward(type) {
                            Text(setARewardFirst).font(.caption.weight(.semibold))
                        }
                    }
                } icon: {
                    Image(systemName: type.systemImage).foregroundStyle(Theme.brandBlue)
                }
            }
            // The setter only asks the server; the switch moves once it has answered.
            Toggle("", isOn: Binding(get: { page.isOn(type) }, set: { on in Task { await turn(type, on: on) } }))
                .labelsHidden()
                .disabled(!page.canSwitch(type) || switching.contains(type))
                .accessibilityLabel(t(type.titleKey))
                .accessibilityHint(page.canSwitch(type) ? "" : setARewardFirst)
        }
    }

    private func load() async {
        do {
            page = try await api.automations()
            loadError = nil
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func turn(_ type: AutomationType, on: Bool) async {
        guard switching.insert(type).inserted else { return }
        defer { switching.remove(type) }
        do {
            page?.replace(try await api.switchAutomation(type, on: on))
        } catch {
            errorMessage = message(for: error, otherwise: "tapMobile.automationDetail.errorSaveBody")
            await load() // the answer may have been lost, or the reward removed elsewhere
        }
    }
}

// MARK: - One automation

struct LoyaltyAutomationDetailView: View {
    let automationType: AutomationType

    @Environment(APIClient.self) private var api
    @Environment(LocationStore.self) private var locations

    @State private var page: LoyaltyAutomations?
    @State private var form: AutomationForm
    @State private var saved: AutomationForm
    @State private var loadError: String?
    @State private var isSwitching = false
    @State private var isSaving = false
    @State private var isSendingTest = false
    @State private var notice: (title: String, body: String)?
    @State private var errorMessage: String?

    init(automationType: AutomationType) {
        self.automationType = automationType
        let blank = AutomationForm(automationType, saved: nil)
        _form = State(initialValue: blank)
        _saved = State(initialValue: blank)
    }

    private var changes: AutomationUpdate { form.changes(to: automationType, since: saved) }
    private var hasChanges: Bool { changes != AutomationUpdate(automationType: automationType.rawValue) }
    private var isManaged: Bool { page?.managedByLinxwell == true }
    private var isRewardMissing: Bool { automationType.hasReward && form.reward.nilIfBlank == nil }

    private var standardSubject: String {
        automationType.defaultSubject.replacingOccurrences(
            of: "{business}", with: locations.current?.name.nilIfBlank ?? text("yourBusiness", "your business"))
    }

    var body: some View {
        Form {
            if let page {
                if isManaged { Section { ManagedByLinxwellNote() } } else { sections(page) }
            }
        }
        .navigationTitle(t(automationType.titleKey))
        .tracksUnsavedEdits(hasChanges)
        .toolbar {
            if page != nil, !isManaged {
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? t("tapMobile.automationDetail.savingButton") : t("tapMobile.automationDetail.saveButton")) {
                        Task { await save() }
                    }
                    .disabled(isSaving || !hasChanges)
                    .accessibilityLabel(isSaving ? t("tapMobile.automationDetail.savingA11y") : t("tapMobile.automationDetail.saveA11y"))
                }
            }
        }
        .loadState(isLoading: page == nil && loadError == nil, hasContent: page != nil, error: loadError) { await load() }
        .task {
            if page == nil { await load() }
            if locations.current == nil { await locations.load() } // for the name in the standard subject
        }
        .alert(notice?.title ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(t("mobile.common.done"), role: .cancel) {}
        } message: { Text(notice?.body ?? "") }
        .errorAlert($errorMessage)
    }

    @ViewBuilder
    private func sections(_ page: LoyaltyAutomations) -> some View {
        Section {
            Toggle(isOn: Binding(get: { page.isOn(automationType) }, set: { on in Task { await turn(on: on) } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t(automationType.titleKey))
                    if let reason = whyNoSwitch(page) {
                        Text(reason).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(!page.canSwitch(automationType) || isSwitching || isSaving)
        } header: {
            Text(t(automationType.subtitleKey)).textCase(nil)
        }

        if automationType.hasReward {
            rewardSection
            timingSection
        }

        Section {
            TextField(standardSubject, text: $form.subject)
                .onChange(of: form.subject) { _, v in
                    if v.count > AutomationForm.subjectMax { form.subject = String(v.prefix(AutomationForm.subjectMax)) }
                }
        } header: {
            Text(t("tapMobile.automationDetail.subjectLabel"))
        } footer: {
            Text(t("tapMobile.automationDetail.subjectHint"))
        }

        Section {
            Button(isSendingTest ? t("tapMobile.automationDetail.sendingTest") : t("tapMobile.automationDetail.sendTest")) {
                Task { await sendTest() }
            }
            .disabled(isSendingTest || isRewardMissing)
        } footer: {
            Text(isRewardMissing ? setARewardFirst : t("tapMobile.automationDetail.sendTestHint"))
        }

        Section(t("tapMobile.automationDetail.howItWorksSection")) {
            ForEach(Array(t(automationType.howItWorksKey).components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, paragraph in
                Text(paragraph).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var rewardSection: some View {
        Section {
            TextField(rewardPlaceholder, text: $form.reward)
                .onChange(of: form.reward) { _, v in
                    if v.count > AutomationForm.rewardMax { form.reward = String(v.prefix(AutomationForm.rewardMax)) }
                }
            HStack {
                Spacer()
                Text("\(form.reward.count)/\(AutomationForm.rewardMax)").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
            }
            FlowLayout(spacing: 8) {
                ForEach(rewardSuggestions, id: \.self) { chip in
                    Button(chip) { form.reward = chip }.buttonStyle(.bordered).buttonBorderShape(.capsule).font(.caption)
                }
            }
        } header: {
            Text(t("tapMobile.automationDetail.rewardSection"))
        } footer: {
            Text(text("rewardHint", "Sent exactly as you type it. Customers show the email when they visit."))
        }
    }

    private var timingSection: some View {
        Section(t("tapMobile.automationDetail.timingSection")) {
            if let timingKey = automationType.timingLabelKey {
                // 0 days since the last visit means nothing: the server would use 30.
                Stepper(value: $form.timing, in: (automationType == .winback ? 1 : 0)...999) {
                    LabeledContent(t(timingKey), value: "\(form.timing)")
                }
            }
            Stepper(value: $form.validDays, in: 1...365) {
                LabeledContent(t("tapMobile.automationDetail.rewardValidDays"), value: "\(form.validDays)")
            }
        }
    }

    private func whyNoSwitch(_ page: LoyaltyAutomations) -> String? {
        guard !page.canSwitch(automationType) else { return nil }
        return isRewardMissing ? setARewardFirst : text("saveRewardFirst", "Save the reward, then switch this on.")
    }

    private func load() async {
        do {
            let loaded = try await api.automations()
            form = AutomationForm(automationType, saved: loaded[automationType])
            saved = form
            page = loaded
            loadError = nil
        } catch is CancellationError {
        } catch {
            // Never show defaults here: saving them would replace the real settings.
            loadError = error.localizedDescription
        }
    }

    private func turn(on: Bool) async {
        guard !isSwitching else { return }
        isSwitching = true
        defer { isSwitching = false }
        do {
            page?.replace(try await api.switchAutomation(automationType, on: on))
        } catch {
            errorMessage = message(for: error, otherwise: "tapMobile.automationDetail.errorSaveBody")
            // Only the switch: what's being typed stays.
            if let now = try? await api.automations() { page = now }
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let sent = form
        do {
            let result = try await api.saveAutomation(changes)
            page?.replace(result)
            saved = AutomationForm(automationType, saved: result)
            if form == sent { form = saved }
            notice = (t("tapMobile.automationDetail.savedTitle"), t("tapMobile.automationDetail.savedBody"))
        } catch {
            errorMessage = message(for: error, otherwise: "tapMobile.automationDetail.errorSaveBody")
        }
    }

    private func sendTest() async {
        isSendingTest = true
        defer { isSendingTest = false }
        do {
            try await api.sendAutomationTest(changes)
            notice = (t("tapMobile.automationDetail.testSentTitle"), t("tapMobile.automationDetail.testSentBody"))
        } catch let error as APIError where error.statusCode == 429 {
            errorMessage = text("tooManyTests", "You can send 5 tests a minute. Wait a moment, then try again.")
        } catch {
            errorMessage = message(for: error, otherwise: "tapMobile.automationDetail.testSentFailed")
        }
    }
}
