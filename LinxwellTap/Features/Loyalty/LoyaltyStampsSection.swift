import SwiftUI

/// Stamps on the Loyalty page: on or off, the rewards they earn, and the switch. The same as the website's.
struct LoyaltyStampsSection: View {
    let programme: LoyaltyProgramme
    /// Stamps were switched, or turned out to be different from what's shown.
    let onChange: (LoyaltyStampsSwitch) -> Void
    /// The answer was lost, so what's shown may be wrong.
    let onUnsure: () async -> Void

    @Environment(APIClient.self) private var api

    @State private var isTurningOff = false
    @State private var isBusy = false
    @State private var isUpdating = false
    /// Until then the switch waits. The phone's own clock, started when the answer came.
    @State private var opensAt: Date?
    @State private var errorMessage: String?

    private var isOn: Bool { programme.stampsOn }

    var body: some View {
        Section {
            if programme.rewards.isEmpty {
                NavigationLink(value: LoyaltyRoute.stampCard) { Label(cardText("addStampCard", "Add a stamp card"), systemImage: "plus.circle.fill") }
            } else {
                LabeledContent(cardText("stampsLabel", "Stamps")) {
                    StatusPill(label: isOn ? cardText("onShort", "On") : cardText("offShort", "Off"), variant: isOn ? .success : .neutral)
                }
                rewards
                // Counts down, so the button comes back by itself.
                TimelineView(.periodic(from: .now, by: opensAt == nil ? 3600 : 1)) { context in
                    let wait = Self.minutes(until: opensAt, now: context.date)
                    VStack(alignment: .leading, spacing: 8) {
                        button(isWaiting: wait > 0)
                        if wait > 0 {
                            Text([isUpdating ? cardText("updating", "Your customers' passes are being updated.") : nil, Self.waitText(wait)]
                                .compactMap { $0 }.joined(separator: " "))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } header: {
            Text(cardText("stampCard", "Stamp card"))
        } footer: {
            if programme.rewards.isEmpty {
                Text(cardText("addStampCardNote", "Customers collect a stamp each visit and earn the rewards you choose. You can turn stamps off and on when you like."))
            } else if !isOn {
                Text(programme.isActive
                     ? cardText("savedNote", "Your stamp card is saved. Customers' stamps come back when you turn it on.")
                     : cardText("offNote", "Customers can't join or collect stamps. The ones they have are kept for when you turn this on."))
            }
        }
        .onChange(of: programme.secondsLeft, initial: true) { _, left in start(left) }
        .alert(cardText("offTitle", "Turn stamps off?"), isPresented: $isTurningOff) {
            Button(cardText("off", "Turn stamps off"), role: .destructive) { Task { await turn(on: false) } }
            Button(cardText("keepOn", "Keep stamps on"), role: .cancel) {}
        } message: {
            Text(cardText("offKeeps", "Stamps disappear from your customers' passes. They keep their stamps, and get them back if you turn this on again. Rewards they've already earned can still be used."))
        }
        .errorAlert($errorMessage)
    }

    @ViewBuilder
    private var rewards: some View {
        if isOn {
            ForEach(programme.rewards, id: \.self) { reward in
                LabeledContent(reward.rewardName, value: stampsText(reward.visitsRequired))
            }
            LabeledContent(cardText("frequency", "Stamp frequency"), value: LoyaltyCardForm.Frequency(cooldown: programme.cooldown).title)
            NavigationLink(value: LoyaltyRoute.stampCard) { Label(cardText("editRewards", "Edit rewards"), systemImage: "gift") }
        }
    }

    private func button(isWaiting: Bool) -> some View {
        Button(role: isOn ? .destructive : nil) {
            if isOn { isTurningOff = true } else { Task { await turn(on: true) } }
        } label: {
            HStack {
                Label(isOn ? cardText("off", "Turn stamps off") : cardText("on", "Turn stamps on"), systemImage: isOn ? "circle.slash" : "checkmark.circle")
                if isBusy { Spacer(); ProgressView() }
            }
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .contentShape(Rectangle())
        }
        // In a row with other words: only the button itself is tapped.
        .buttonStyle(.borderless)
        .disabled(isBusy || isWaiting)
    }

    private func start(_ seconds: Int?) {
        opensAt = seconds.flatMap { $0 > 0 ? Date.now.addingTimeInterval(Double($0)) : nil }
    }

    private func turn(on: Bool) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            switch try await api.setStamps(on: on) {
            case .switched(let now):
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                isUpdating = true
                show(now)
            case .tooSoon(let now):
                show(now)
                errorMessage = Self.waitText(Self.minutes(until: opensAt, now: .now))
            case .noReward:
                errorMessage = cardText("needsReward", "Add a reward to your stamp card first.")
                await onUnsure()
            }
        } catch {
            errorMessage = cardText("switchFailed", "We couldn't tell whether stamps were switched. Check here before you try again.")
            await onUnsure()
        }
    }

    private func show(_ now: LoyaltyStampsSwitch) {
        start(now.secondsLeft)
        onChange(now)
    }

    /// Rounded up, as the server says it; 0 when it can be switched now.
    static func minutes(until end: Date?, now: Date) -> Int {
        guard let end else { return 0 }
        return max(0, Int((end.timeIntervalSince(now) / 60).rounded(.up)))
    }

    static func waitText(_ minutes: Int) -> String {
        minutes <= 1 ? cardText("waitOne", "You can switch again in 1 minute.")
                     : cardText("waitMany", "You can switch again in {{count}} minutes.", ["count": minutes])
    }
}
