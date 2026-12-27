import SwiftUI

/// One customer: how far they are to each reward, their history, and adding a stamp or using a reward.
struct LoyaltyCustomerDetailView: View {
    let customer: LoyaltyCustomerSummary

    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss

    @State private var detail: LoyaltyCustomerDetail?
    @State private var loadError: String?
    @State private var isWorking = false
    @State private var isDeleting = false
    @State private var confirmDelete = false
    @State private var use: Use?
    /// The answer was lost: trying again keeps the same request, so the reward is used once.
    @State private var lostUse: Use?
    @State private var tooSoon: TooSoon?
    @State private var notice: Notice?
    @State private var errorMessage: String?

    private struct Use { let reward: LoyaltyRewardBalance; let requestId = UUID().uuidString.lowercased() }
    private struct TooSoon { let last: String?; let cooldown: String? }
    private struct Notice { let title: String; let body: String }

    private var displayName: String { customer.firstName.nilIfBlank ?? t("tapMobile.customerDetail.noName") }

    var body: some View {
        rewardQuestions
            .navigationTitle(displayName)
            .navigationBarTitleDisplayMode(.inline)
            .task { await load() }
            .refreshable { await load() }
            .confirmationDialog(t("tapMobile.customerDetail.deleteTitle"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(t("tapMobile.customerDetail.deleteButton"), role: .destructive) { Task { await delete() } }
            } message: {
                Text(t("tapMobile.customerDetail.deleteConfirm", ["name": customer.firstName.nilIfBlank ?? customer.email.nilIfBlank ?? displayName]))
            }
            .alert(notice?.title ?? "", isPresented: shown($notice)) {
                Button(t("mobile.common.done"), role: .cancel) {}
            } message: { Text(notice?.body ?? "") }
            .errorAlert($errorMessage)
    }

    private var rewardQuestions: some View {
        list
            .alert(cardText("useTitle", "Use this reward?"), isPresented: shown($use), presenting: use) { use in
                Button(cardText("use", "Use reward")) { Task { await redeem(use) } }
                Button(t("mobile.common.cancel"), role: .cancel) {}
            } message: { use in
                Text(cardText("useBody", "{{reward}} for {{name}}. This can't be undone.", ["reward": use.reward.rewardName, "name": displayName]))
            }
            .alert(cardText("lostTitle", "No answer"), isPresented: shown($lostUse), presenting: lostUse) { use in
                Button(cardText("tryAgain", "Try again")) { Task { await redeem(use) } }
                Button(t("mobile.common.close"), role: .cancel) { Task { await load() } }
            } message: { _ in
                Text(cardText("lostBody", "We couldn't tell whether the reward was used. Try again: it's only ever used once."))
            }
            .alert(cardText("soonTitle", "Too soon for another stamp"), isPresented: shown($tooSoon), presenting: tooSoon) { _ in
                Button(cardText("anyway", "Add anyway")) { Task { await stamp(anyway: true) } }
                Button(t("mobile.common.cancel"), role: .cancel) {}
            } message: { Text(soonText($0)) }
    }

    private func shown<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding { value.wrappedValue != nil } set: { if !$0 { value.wrappedValue = nil } }
    }

    // MARK: The page

    private var list: some View {
        List {
            header
            if let detail {
                if let membership = detail.membership {
                    progress(membership, detail.rewards ?? [])
                } else {
                    Section { Text(cardText("notMember", "They don't have this location's loyalty card.")).foregroundStyle(.secondary) }
                }
                history(detail.history)
            } else if let loadError {
                Section {
                    Text(loadError).foregroundStyle(.secondary)
                    Button(t("mobile.common.retry")) { Task { await load() } }
                }
            } else {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
            Section {
                if detail?.membership != nil {
                    Button { Task { await stamp(anyway: false) } } label: {
                        Label(isWorking ? t("tapMobile.customerDetail.stamping") : t("tapMobile.customerDetail.addStamp"), systemImage: "star")
                    }
                    .disabled(isWorking)
                }
                Button(role: .destructive) { confirmDelete = true } label: {
                    Label(isDeleting ? t("tapMobile.customerDetail.deleting") : t("tapMobile.customerDetail.deleteCustomer"), systemImage: "trash")
                }
                .disabled(isDeleting)
            }
        }
    }

    private var header: some View {
        Section {
            VStack(spacing: 8) {
                InitialsAvatar(name: customer.firstName.nilIfBlank ?? customer.email, size: 64)
                Text(displayName).font(.title3.bold())
                if !customer.email.isEmpty { Text(customer.email).font(.subheadline).foregroundStyle(.secondary) }
                HStack(spacing: 6) {
                    if customer.marketingOptIn {
                        StatusPill(label: t("tapMobile.customerDetail.marketingConsent"), variant: .info)
                    }
                    if !customer.status.isEmpty {
                        StatusPill(label: customer.status, variant: customer.status == "active" ? .success : .neutral)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
    }

    private func progress(_ membership: LoyaltyCustomerDetail.Membership, _ rewards: [LoyaltyRewardBalance]) -> some View {
        Section {
            ForEach(rewards) { reward in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(reward.rewardName).font(.headline)
                        Spacer(minLength: 8)
                        if reward.available > 0 {
                            StatusPill(label: reward.available == 1 ? cardText("ready", "Ready") : cardText("readyMany", "{{count}} ready", ["count": reward.available]),
                                       variant: .success)
                        }
                    }
                    Text(cardText("progress", "{{count}} of {{stamps}}", ["count": reward.progress, "stamps": stampsText(reward.visitsRequired)]))
                        .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    ProgressView(value: min(Double(reward.progress) / Double(max(reward.visitsRequired, 1)), 1))
                        .tint(Theme.loyaltyAccent).accessibilityHidden(true)
                    if reward.available > 0 {
                        Button(cardText("use", "Use reward")) { use = Use(reward: reward) }
                            .buttonStyle(.bordered).disabled(isWorking)
                            .accessibilityLabel(cardText("useA11y", "Use reward: {{reward}}", ["reward": reward.rewardName]))
                    }
                }
                .padding(.vertical, 4)
            }
            LabeledContent(t("tapMobile.customerDetail.statTotalEarned"), value: stampsText(membership.visitCount))
            LabeledContent(t("tapMobile.customerDetail.statRedeemed"), value: "\(rewards.reduce(0) { $0 + $1.redeemed })")
            if let joined = customer.createdAt, !joined.isEmpty {
                LabeledContent(t("tapMobile.customerDetail.joined"), value: Formatting.mediumDate(joined))
            }
            if let last = detail?.history.first(where: { $0.type == "stamp_given" })?.date ?? customer.lastStampAt {
                LabeledContent(t("tapMobile.customerDetail.lastVisit"), value: Formatting.mediumDate(last))
            }
        }
    }

    private func history(_ entries: [LoyaltyHistoryEntry]) -> some View {
        Section(t("tapMobile.customerDetail.stampHistory")) {
            if entries.isEmpty { Text(t("tapMobile.customerDetail.noHistory")).foregroundStyle(.secondary) }
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                LoyaltyEventRow(name: nil, type: entry.type, rewardName: entry.rewardName, byName: entry.byName, date: Formatting.dateTime(entry.date))
            }
        }
    }

    // MARK: Actions

    private func load() async {
        do {
            detail = try await api.loyaltyCustomer(customer.customerId)
            loadError = nil
        } catch is CancellationError {
        } catch {
            // What was loaded before stays.
            loadError = error.localizedDescription
        }
    }

    private func stamp(anyway: Bool) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let before = detail?.membership?.visitCount
        do {
            switch try await api.stampCustomer(customer.customerId, anyway: anyway) {
            case .added(let count):
                await load()
                stamped(count)
            case .tooSoon(let last, let cooldown):
                tooSoon = TooSoon(last: last, cooldown: cooldown)
            case .refused(let code):
                errorMessage = Self.refusal(code)
                await load()
            }
        } catch let error as APIError where error.statusCode != nil {
            errorMessage = t("tapMobile.customerDetail.stampFailed")
        } catch {
            // Never sent again by itself: look at their stamps instead.
            if let now = try? await api.loyaltyCustomer(customer.customerId) {
                detail = now
                if let before, let count = now.membership?.visitCount, count > before { return stamped(count) }
                errorMessage = cardText("stampNotAdded", "The stamp wasn't added. Please try again.")
            } else {
                errorMessage = cardText("stampUnknown", "We couldn't tell whether the stamp was added. Pull down to refresh and check their stamps before you add another.")
            }
        }
    }

    private func stamped(_ count: Int) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        notice = Notice(title: t("tapMobile.customerDetail.stampedTitle"),
                        body: cardText("stampedBody", "{{name}} has collected {{stamps}}.", ["name": displayName, "stamps": stampsText(count)]))
    }

    private func soonText(_ soon: TooSoon) -> String {
        let wait = switch soon.cooldown {
        case "1h": cardText("wait1h", "Your card waits 1 hour between stamps.")
        case "4h": cardText("wait4h", "Your card waits 4 hours between stamps.")
        case "12h": cardText("wait12h", "Your card waits 12 hours between stamps.")
        case "24h": cardText("wait24h", "Your card waits 24 hours between stamps.")
        default: ""
        }
        let last = Formatting.dateTime(soon.last)
        return [last.isEmpty ? "" : cardText("lastStamp", "Their last stamp was on {{date}}.", ["date": last]), wait]
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func refusal(_ code: String) -> String {
        switch code {
        case "already_today": cardText("alreadyToday", "They already have a stamp today. A card can only have one a day.")
        case "programme_inactive": cardText("stampsOff", "Stamps are turned off. Turn them on in your loyalty card first.")
        case "membership_inactive": cardText("cardInactive", "This customer's card isn't active.")
        case "duplicate": cardText("duplicate", "This stamp was already added.")
        default: t("tapMobile.customerDetail.stampFailed")
        }
    }

    private func redeem(_ use: Use) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await api.redeemReward(use.reward.id, customerId: customer.customerId, requestId: use.requestId)
            await load()
            switch result {
            case .used:
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                notice = Notice(title: cardText("usedTitle", "Reward used"), body: use.reward.rewardName)
            case .noneReady:
                errorMessage = cardText("noneReady", "This reward isn't ready any more. It may have been used on another phone.")
            case .removed:
                errorMessage = cardText("rewardGone", "This reward isn't on your card any more.")
            }
        } catch let error as APIError where (400..<500).contains(error.statusCode ?? 0) {
            errorMessage = cardText("useFailed", "The reward wasn't used. Please try again.")
        } catch {
            lostUse = use
        }
    }

    private func delete() async {
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await api.deleteLoyaltyCustomer(customer.customerId)
            dismiss()
        } catch {
            errorMessage = t("tapMobile.customerDetail.deleteFailed")
        }
    }
}

/// What happened, which reward and who did it. With a name in lists of several customers.
struct LoyaltyEventRow: View {
    let name: String?
    let type: String
    let rewardName: String?
    let byName: String?
    let date: String

    private var event: (title: String, icon: String) {
        switch type {
        case "stamp_given": (cardText("eventStamp", "Stamp"), "star.fill")
        case "stamp_voided": (cardText("eventVoided", "Stamp taken back"), "star.slash")
        case "reward_redeemed": (cardText("eventReward", "Reward used"), "gift.fill")
        case "email_sent": (cardText("eventEmail", "Email sent"), "envelope.fill")
        default: (cardText("eventOther", "Updated"), "circle.fill")
        }
    }

    private var detail: String {
        [name == nil ? nil : event.title, rewardName?.nilIfBlank, byName?.nilIfBlank.map { cardText("by", "by {{name}}", ["name": $0]) }, date.nilIfBlank]
            .compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            IconTile(systemImage: event.icon, color: Theme.loyaltyAccent)
            VStack(alignment: .leading, spacing: 2) {
                Text(name ?? event.title).font(.subheadline.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
