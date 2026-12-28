import Foundation

/// The loyalty card page's form: what it starts from, what it sends, and what it warns about.
/// The same rules as the website's `lib/loyalty/card-form.ts`.
struct LoyaltyCardForm: Equatable {
    static let maxRewards = 5
    static let maxStamps = 100
    static let messageMax = 100
    /// The server's own colours when none are saved.
    static let plainBackground = "#F6F8FC"
    static let plainText = "#244054"

    enum RewardKind: String, CaseIterable {
        case custom = "CUSTOM", percent = "PERCENT_DISCOUNT", fixed = "FIXED_DISCOUNT"
    }

    /// How often a customer can have a stamp at each location, as the server names it.
    enum Frequency: String, CaseIterable {
        case unlimited = "none", hourly = "1h", fourHourly = "4h", daily = "day"
        /// A new card starts on one a day. The server saves the old "12h" and "24h" as "day".
        init(cooldown: String?) { self = Self(rawValue: cooldown ?? "") ?? .daily }

        var title: String {
            switch self {
            case .unlimited: cardText("noLimit", "No limit")
            case .hourly: cardText("perHour", "1 per hour")
            case .fourHourly: cardText("per4Hours", "1 per 4 hours")
            case .daily: cardText("perDay", "1 per day")
            }
        }

        /// Said when a stamp is too soon.
        var reason: String {
            switch self {
            case .unlimited: ""
            case .hourly: cardText("wait1h", "Your card asks for at least 1 hour between stamps.")
            case .fourHourly: cardText("wait4h", "Your card asks for at least 4 hours between stamps.")
            case .daily: cardText("waitDay", "Your card gives one stamp a day at each location.")
            }
        }
    }

    struct Reward: Equatable, Identifiable {
        /// The server's once saved.
        let id: String
        let isSaved: Bool
        var kind = RewardKind.custom
        /// What a custom reward is. The server words the others.
        var name = ""
        /// "10" percent, or pounds ("5" or "5.00").
        var amount = ""
        var stamps: Int

        /// A new one.
        init(stamps: Int) {
            id = "new-\(UUID().uuidString)"
            isSaved = false
            self.stamps = stamps
        }

        init(_ tier: LoyaltyRewardTier) {
            id = tier.id ?? "tier-\(tier.sortOrder)"
            isSaved = tier.id != nil
            kind = RewardKind(rawValue: tier.rewardType ?? "") ?? .custom
            stamps = tier.visitsRequired
            let value = tier.rewardValue ?? 0
            switch kind {
            case .custom: name = tier.rewardName
            case .percent: amount = value.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never))
            case .fixed: amount = String(format: "%.2f", value / 100)
            }
        }

        /// Percent, or pence; nil when it isn't an amount the server takes.
        var value: Double? {
            if kind == .custom { return 0 }
            let text = amount.trimmed.replacingOccurrences(of: ",", with: ".")
            guard text.range(of: #"^\d{1,6}(\.\d{1,2})?$"#, options: .regularExpression) != nil,
                  let number = Double(text), number > 0 else { return nil }
            if kind == .percent { return number <= 100 ? number : nil }
            return (number * 100).rounded()
        }

        /// As the card words it.
        var title: String {
            switch kind {
            case .custom: name.nilIfBlank ?? cardText("reward", "Reward")
            case .percent: "\(amount.trimmed)% off"
            case .fixed: "£\(amount.trimmed) off"
            }
        }

        fileprivate var problem: String? {
            switch kind {
            case .custom where name.nilIfBlank == nil: cardText("problemReward", "Say what they get for each reward.")
            case .custom where name.trimmed.utf16.count > 100: cardText("problemRewardLong", "A reward can be up to 100 characters.")
            case .percent where value == nil: cardText("problemPercent", "The percentage must be between 1 and 100.")
            case .fixed where value == nil: cardText("problemAmount", "Enter how much they get off, like 5.00.")
            default: nil
            }
        }

        fileprivate var body: LoyaltyCardBody.Reward {
            .init(id: isSaved ? id : nil, rewardType: kind.rawValue, rewardValue: value ?? 0,
                  rewardName: kind == .custom ? name.trimmed : "", visitsRequired: stamps)
        }
    }

    /// The main reward first. None: a rewards pass without a stamp card.
    var rewards: [Reward]
    var frequency: Frequency
    var showNearby: Bool
    var name: String
    var description: String
    /// Always with both colours.
    var look: PassAppearance

    /// `stampCard`: with a first, empty reward when there is none yet.
    init(_ programme: LoyaltyProgramme?, businessName: String, stampCard: Bool = true) {
        let tiers = (programme?.rewards ?? []).map(Reward.init)
        rewards = tiers.isEmpty && stampCard ? [Reward(stamps: 10)] : tiers
        frequency = Frequency(cooldown: programme?.cooldown)
        showNearby = programme?.showNearby ?? false
        name = programme?.name.nilIfBlank ?? businessName.nilIfBlank ?? cardText("defaultName", "Rewards")
        description = programme?.description ?? ""
        look = programme?.passAppearance ?? PassAppearance()
        look.bgColor = look.bgColor?.nilIfBlank ?? Self.plainBackground
        look.textColor = look.textColor?.nilIfBlank ?? Self.plainText
        look.logoUrl = look.logoUrl?.nilIfBlank
        look.coverUrl = look.coverUrl?.nilIfBlank
    }

    // MARK: Editing

    var canAddReward: Bool { rewards.count < Self.maxRewards }

    /// Twice the hardest one, to start from.
    mutating func addReward() {
        guard canAddReward else { return }
        rewards.append(Reward(stamps: min(Self.maxStamps, (rewards.map(\.stamps).max() ?? 5) * 2)))
    }

    var place: (latitude: Double, longitude: Double)? {
        get {
            guard let latitude = Double(look.latitude ?? ""), let longitude = Double(look.longitude ?? "") else { return nil }
            return (latitude, longitude)
        }
        set {
            look.latitude = newValue.map { String(format: "%.5f", $0.latitude) }
            look.longitude = newValue.map { String(format: "%.5f", $0.longitude) }
        }
    }

    // MARK: Checks

    /// What to put right before it can be saved.
    var problem: String? {
        if let problem = rewards.lazy.compactMap(\.problem).first { return problem }
        if name.nilIfBlank == nil { return cardText("problemName", "Give the card a name.") }
        if name.trimmed.utf16.count > 100 { return cardText("problemNameLong", "The name can be up to 100 characters.") }
        if description.trimmed.utf16.count > 500 { return cardText("problemDescription", "The description can be up to 500 characters.") }
        if showNearby, place == nil { return cardText("problemPlace", "Show where your business is, or switch off the lock screen.") }
        return nil
    }

    /// What changing the stamps does to customers who are collecting. Nobody loses a reward they've earned.
    func stampsWarning(since saved: Self) -> String? {
        let changed = rewards.contains { reward in reward.isSaved && saved.rewards.contains { $0.id == reward.id && $0.stamps != reward.stamps } }
        return changed ? cardText("warnStamps", "Customers keep their stamps and any reward they've already earned. The new number counts from their next stamp.") : nil
    }

    /// The two colours are too close for the card's small words (4.5:1).
    var isHardToRead: Bool {
        guard let a = Self.luminance(look.bgColor), let b = Self.luminance(look.textColor) else { return false }
        return (max(a, b) + 0.05) / (min(a, b) + 0.05) < 4.5
    }

    private static func luminance(_ hex: String?) -> Double? {
        guard let hex = hex?.trimmed.replacingOccurrences(of: "#", with: ""), hex.count == 6, let number = UInt(hex, radix: 16) else { return nil }
        let light = [number >> 16, number >> 8, number].map { part -> Double in
            let c = Double(part & 0xFF) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * light[0] + 0.7152 * light[1] + 0.0722 * light[2]
    }

    // MARK: Saving

    /// Only the rewards that changed since `saved` are sent. Says nothing about stamps being on or off, so saving
    /// leaves them as they are; only without a saved reward does it say whether this is a stamp card.
    func body(since saved: Self) -> LoyaltyCardBody {
        let main = rewards.first?.body
        return LoyaltyCardBody(
            name: name.trimmed, description: description.trimmed, cooldown: frequency.rawValue, showNearby: showNearby,
            // The whole design each time: one left out is cleared.
            passAppearance: PassAppearance(bgColor: look.bgColor, textColor: look.textColor, coverUrl: look.coverUrl, logoUrl: look.logoUrl,
                                           lockScreenMessage: look.lockScreenMessage?.nilIfBlank, latitude: look.latitude, longitude: look.longitude),
            stampsEnabled: saved.rewards.contains(where: \.isSaved) ? nil : !rewards.isEmpty,
            rewardType: main?.rewardType, rewardValue: main?.rewardValue, rewardName: main?.rewardName, visitsRequired: main?.visitsRequired,
            levels: rewards.dropFirst().filter { !saved.rewards.contains($0) }.map(\.body)
        )
    }

    /// The same card, whatever ids the server gave its rewards. Tells whether a save whose answer was lost went through.
    func isSameCard(as other: Self) -> Bool {
        func plain(_ form: Self) -> LoyaltyCardBody {
            let nothing = Self(nil, businessName: "")
            var body = form.body(since: nothing)
            body.levels = body.levels.map { .init(id: nil, rewardType: $0.rewardType, rewardValue: $0.rewardValue, rewardName: $0.rewardName, visitsRequired: $0.visitsRequired) }
            return body
        }
        return plain(self) == plain(other)
    }
}

/// PUT body for `/api/loyalty/programme`. A field left out keeps its saved value.
struct LoyaltyCardBody: Encodable, Equatable {
    /// An extra reward. With an id it changes that one, without it adds one.
    struct Reward: Encodable, Equatable {
        var id: String?
        var rewardType: String
        var rewardValue: Double
        var rewardName: String
        var visitsRequired: Int
    }

    var name: String
    var description: String
    var cooldown: String
    var showNearby: Bool
    var passAppearance: PassAppearance
    /// Only sent while no reward is saved: false makes a pass without a stamp card.
    var stampsEnabled: Bool?
    var rewardType: String?
    var rewardValue: Double?
    var rewardName: String?
    var visitsRequired: Int?
    var levels: [Reward]
}

/// Words for the loyalty card and its customers, in English until they're translated.
func cardText(_ key: String, _ english: String, _ params: [String: CustomStringConvertible] = [:]) -> String {
    t("tapMobile.loyaltyCard.\(key)", default: english, params)
}

/// "1 stamp", "8 stamps".
func stampsText(_ count: Int) -> String {
    count == 1 ? cardText("oneStamp", "1 stamp") : cardText("stamps", "{{count}} stamps", ["count": count])
}

/// "4 of 6 stamps": where someone is on the card.
func onCardText(_ count: Int, of length: Int) -> String {
    cardText("progress", "{{count}} of {{stamps}}", ["count": count, "stamps": stampsText(length)])
}

/// Said after a stamp. The top reward finishes the card, so they are then back at 0.
func stampedText(name: String, tripStamps: Int?, tripLength: Int?) -> String {
    guard let tripStamps, let tripLength, tripLength > 0 else { return cardText("stampedPlain", "{{name}} has another stamp.", ["name": name]) }
    return tripStamps == 0
        ? cardText("stampedFinished", "{{name}} has finished their card. Their next stamp starts a new one.", ["name": name])
        : cardText("stampedOnCard", "{{name}} now has {{progress}}.", ["name": name, "progress": onCardText(tripStamps, of: tripLength)])
}

extension LoyaltyRewardBalance {
    var readyText: String { available == 1 ? cardText("ready", "Ready") : cardText("readyMany", "{{count}} ready", ["count": available]) }
}
