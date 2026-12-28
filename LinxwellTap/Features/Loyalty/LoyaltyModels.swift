import Foundation

// MARK: - Programme (use-loyalty-programme.ts / use-stamp-card.ts)

struct LoyaltyReward: Codable, Hashable {
    var id: String?
    var rewardType: String?
    var rewardValue: Double?
    var visitsRequired: Int?
    var rewardName: String?
    var minSpendPence: Int?
}

struct LoyaltyRewardTier: Codable, Hashable, Identifiable {
    var id: String?
    var rewardName: String
    var visitsRequired: Int
    var sortOrder: Int
    var rewardType: String?
    var rewardValue: Double?
    var minSpendPence: Int?
}

struct PassAppearance: Codable, Hashable {
    var bgColor: String?
    var textColor: String?
    var coverUrl: String?
    var logoUrl: String?
    var lockScreenMessage: String?
    var latitude: String?
    var longitude: String?
}

struct LoyaltyProgramme: Codable, Hashable {
    var id: String
    var name: String
    var description: String?
    /// False: nobody can join, and no stamps. Older versions of the app turned a card off this way.
    var isActive: Bool
    /// Stamps can be collected now.
    var stampsEnabled: Bool?
    /// Until stamps can be switched off or on again.
    var secondsLeft: Int?
    var autoEarnEnabled: Bool?
    var cooldown: String?
    var showNearby: Bool?
    var passAppearance: PassAppearance?
    var termsLocked: Bool?
    var reward: LoyaltyReward?
    var rewardTiers: [LoyaltyRewardTier]?

    var stampsOn: Bool { stampsEnabled ?? isActive }
    /// The main reward first.
    var rewards: [LoyaltyRewardTier] { (rewardTiers ?? []).sorted { $0.sortOrder < $1.sortOrder } }
}

/// Whether stamps are on, and how long until they can be switched again.
struct LoyaltyStampsSwitch: Decodable, Equatable {
    var stampsEnabled: Bool
    var secondsLeft: Int
}

enum LoyaltySwitchResult: Equatable {
    case switched(LoyaltyStampsSwitch)
    /// Nothing changed: each switch updates every customer's card, so there are 5 minutes between two.
    case tooSoon(LoyaltyStampsSwitch)
    /// Nothing changed: there's no reward to collect stamps for.
    case noReward
}

struct LoyaltyInsightsStats: Decodable, Hashable {
    var newCustomers: Int
    var stampsGiven: Int
    var rewardsRedeemed: Int
    var activePassHolders: Int
}

struct TimeseriesPoint: Decodable, Hashable, Identifiable {
    var date: String
    var count: Int
    var id: String { date }
}

/// Someone who collected the most in the period.
struct LoyaltyTopCustomer: Decodable, Hashable, Identifiable {
    var membershipId: String
    var customerId: String
    var name: String?
    var stamps: Int
    var rewards: Int
    var id: String { membershipId }
}

struct LoyaltyActivity: Decodable, Hashable, Identifiable {
    var id: String
    var type: String
    var date: String
    var customerId: String
    var name: String?
    var rewardName: String?
    var byName: String?
}

struct LoyaltyInsightsResponse: Decodable {
    var stats: LoyaltyInsightsStats
    var timeseries: [TimeseriesPoint]?
    var stampsTimeseries: [TimeseriesPoint]?
    var rewardsTimeseries: [TimeseriesPoint]?
    var topMembers: [LoyaltyTopCustomer]?
}

// MARK: - Customers (use-loyalty-customers.ts)

/// Decoded with `.convertFromSnakeCase` (`visit_count` → `visitCount`, nested `customers`).
struct LoyaltyCustomer: Decodable, Identifiable, Hashable {
    struct Contact: Decodable, Hashable {
        var firstName: String?
        var lastName: String?
        var email: String?
        var phone: String?
        var marketingOptIn: Bool?
    }

    var id: String
    var customerId: String?
    var status: String?
    /// All their stamps ever. Where they are on the card is `tripStamps` of `tripLength`.
    var visitCount: Int?
    var tripStamps: Int?
    var tripLength: Int?
    var joinedAt: String?
    var createdAt: String?
    var lastStampAt: String?
    var firstName: String?
    var email: String?
    var marketingOptIn: Bool?
    var customers: Contact?
    /// Ready to use now, over every reward on the card.
    var rewardsAvailable: Int?

    var displayFirstName: String { firstName?.nilIfBlank ?? customers?.firstName ?? "" }
    var displayEmail: String { email?.nilIfBlank ?? customers?.email ?? "" }
    var displayName: String {
        [displayFirstName, customers?.lastName ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

struct LoyaltyCustomersResponse: Decodable {
    var customers: [LoyaltyCustomer]
    var total: Int?
    var stampsEnabled: Bool?
}

/// Data passed to the detail screen (RN passes these as route params).
struct LoyaltyCustomerSummary: Hashable {
    var customerId: String
    var firstName: String
    var email = ""
    var marketingOptIn = false
    var status = ""
    var createdAt: String?
    var lastStampAt: String?

    /// Nil without a `customerId`: the row's own id is the membership's, which the routes don't take.
    init?(_ customer: LoyaltyCustomer) {
        guard let id = customer.customerId?.nilIfBlank else { return nil }
        customerId = id
        firstName = customer.displayFirstName
        email = customer.displayEmail
        marketingOptIn = customer.marketingOptIn ?? customer.customers?.marketingOptIn ?? false
        status = customer.status ?? ""
        createdAt = customer.joinedAt ?? customer.createdAt
        lastStampAt = customer.lastStampAt?.nilIfBlank
    }

    /// From a list that only has their name.
    init(customerId: String, name: String?) {
        self.customerId = customerId
        firstName = name ?? ""
    }
}

/// `actor` is a code, so it isn't read.
struct LoyaltyHistoryEntry: Decodable, Hashable {
    var type: String
    var byName: String?
    var rewardName: String?
    var date: String
}

/// What someone has of one reward. Each is earned once on each trip through the card, and kept until it's used.
/// The server works it all out.
struct LoyaltyRewardBalance: Decodable, Hashable, Identifiable {
    var rewardDefinitionId: String
    var rewardName: String
    var visitsRequired: Int
    var earned: Int
    var redeemed: Int
    /// Earned and not used yet.
    var available: Int
    /// Stamps on this card towards it. Full once it's earned on this card, also after it's used.
    var progress: Int
    var earnedThisTrip: Bool?
    /// False: not on the card any more, but still theirs to use.
    var onCard: Bool?
    var id: String { rewardDefinitionId }
}

struct LoyaltyCustomerDetail: Decodable {
    struct Membership: Decodable { var visitCount: Int }
    var history: [LoyaltyHistoryEntry]
    /// Nil: they don't have this location's card.
    var membership: Membership?
    var rewards: [LoyaltyRewardBalance]?
    /// Where they are on the card.
    var tripStamps: Int?
    var tripLength: Int?
    /// To the nearest reward.
    var stampsToGo: Int?
}

enum LoyaltyStampResult: Equatable {
    case added(visitCount: Int)
    /// Sooner than the card's stamp frequency. Nothing was added; the owner can add it anyway.
    case tooSoon(last: String?, frequency: LoyaltyCardForm.Frequency)
    case refused(code: String)
}

enum LoyaltyRedeemResult: Equatable { case used, noneReady, removed }

// MARK: - Segments (use-customer-settings.ts)

struct LoyaltySegments: Codable, Hashable {
    var segRegularVisits: Int = 4
    var segRegularMonths: Int = 3
    var segLapsedDays: Int = 45
    var segVipTopPct: Int = 10
    var segVipMinVisits: Int = 6
    var venueType: String = "other"
    var askMailingList: Bool = false

    static let venueTypes = [
        "salon", "barbershop", "spa", "nails", "clinic", "restaurant", "cafe",
        "bar", "pub", "gym", "studio", "hotel", "shop", "retail", "other",
    ]
}

// MARK: - Campaigns (use-campaigns.ts)

struct LoyaltyCampaign: Decodable, Identifiable, Hashable {
    var id: String
    var segment: String?
    var rewardText: String?
    var timing: String?
    var status: String
    var sendCount: Int?
    var validDays: Int?
    var sentAt: String?
    var createdAt: String?
}

struct CampaignCounts: Decodable, Hashable {
    var inGroup: Int
    var noMarketing: Int
    var emailedRecently: Int
    var hasUnusedReward: Int
    var eligible: Int
}

struct CampaignUsage: Decodable, Hashable {
    var campaignsThisMonth: Int
    var emailsThisMonth: Int
    var activeRecurring: Int?
}

struct CampaignCountsResponse: Decodable {
    var counts: CampaignCounts
    var usage: CampaignUsage?
}

struct CreateCampaignBody: Encodable {
    var segment: String
    var rewardText: String
    var subjectLine: String?
    var timing: String
    var validDays: Int
    var remindBeforeExpiry: Bool
}

// MARK: - Automations (use-automations.ts)

enum AutomationType: String, CaseIterable, Codable, Hashable {
    case welcome, birthday, winback, review

    var systemImage: String {
        switch self {
        case .welcome: "heart"
        case .birthday: "gift"
        case .winback: "bubble.left"
        case .review: "star.bubble"
        }
    }

    var titleKey: String { "tapMobile.automationDetail.\(rawValue).title" }
    var subtitleKey: String { "tapMobile.automationDetail.\(rawValue).subtitle" }
    var timingLabelKey: String? { self == .review ? nil : "tapMobile.automationDetail.\(rawValue).timingLabel" }
    var howItWorksKey: String { "tapMobile.automationDetail.\(rawValue).howItWorks" }
    var hasReward: Bool { self != .review }

    var timingDefault: Int {
        switch self {
        case .welcome: 24
        case .birthday: 5
        case .winback: 30
        case .review: 0
        }
    }

    var validDaysDefault: Int {
        switch self {
        case .welcome: 14
        case .birthday, .winback: 30
        case .review: 0
        }
    }

    /// The subject the server uses when none is saved.
    var defaultSubject: String {
        switch self {
        case .welcome: "Welcome to {business}"
        case .birthday: "A birthday treat from {business}"
        case .winback: "We\u{2019}ve missed you at {business}"
        case .review: "Would you review {business} on Google?"
        }
    }
}

struct LoyaltyAutomation: Decodable, Identifiable, Hashable {
    var automationType: String
    var isEnabled: Bool
    /// Hours for welcome, days for birthday and win-back, unused for review.
    var timingHours: Int?
    var validDays: Int?
    var subjectLine: String?
    var rewardText: String?

    var id: String { automationType }
}

/// What `/api/loyalty/automations` answers. A type that isn't listed is off and has no reward.
struct LoyaltyAutomations: Decodable, Hashable {
    var automations: [LoyaltyAutomation]
    /// The page belongs to a Linxwell salon: Linxwell sends these emails, so nothing can be switched here.
    var managedByLinxwell: Bool?

    subscript(_ type: AutomationType) -> LoyaltyAutomation? {
        automations.first { $0.automationType == type.rawValue }
    }

    func isOn(_ type: AutomationType) -> Bool { self[type]?.isEnabled ?? false }

    /// The server refuses to switch on an email without the reward it gives.
    func needsReward(_ type: AutomationType) -> Bool { type.hasReward && self[type]?.rewardText?.nilIfBlank == nil }

    /// It can always be switched off.
    func canSwitch(_ type: AutomationType) -> Bool { isOn(type) || !needsReward(type) }

    mutating func replace(_ saved: LoyaltyAutomation) {
        automations.removeAll { $0.automationType == saved.automationType }
        automations.append(saved)
    }
}

/// A change to one automation. The server keeps everything left out; an empty text clears it.
struct AutomationUpdate: Encodable, Equatable {
    var automationType: String
    var isEnabled: Bool?
    var rewardText: String?
    var timingHours: Int?
    var validDays: Int?
    var subjectLine: String?
}

/// What the owner edits on an automation's screen. The switch isn't part of it: it saves at once.
struct AutomationForm: Equatable {
    static let rewardMax = 80
    static let subjectMax = 200

    var reward: String
    var timing: Int
    var validDays: Int
    var subject: String

    init(_ type: AutomationType, saved: LoyaltyAutomation?) {
        reward = String((saved?.rewardText ?? "").prefix(Self.rewardMax))
        timing = saved?.timingHours ?? type.timingDefault
        validDays = saved?.validDays ?? type.validDaysDefault
        // Older versions of the app saved the standard subject as if the owner had written it.
        subject = saved?.subjectLine.flatMap { $0 == type.defaultSubject ? nil : $0 } ?? ""
    }

    /// Only what changed, so an edit made elsewhere meanwhile isn't undone.
    func changes(to type: AutomationType, since old: AutomationForm) -> AutomationUpdate {
        func changed(_ field: KeyPath<AutomationForm, String>) -> String? {
            let value = self[keyPath: field].trimmed
            return value == old[keyPath: field].trimmed ? nil : value
        }
        return AutomationUpdate(
            automationType: type.rawValue, rewardText: type.hasReward ? changed(\.reward) : nil,
            timingHours: timing == old.timing ? nil : timing, validDays: validDays == old.validDays ? nil : validDays,
            subjectLine: changed(\.subject)
        )
    }
}

/// Quick-pick reward texts shared by campaigns and automations. They suit any kind of business.
let rewardSuggestions = ["20% off your next visit", "\u{00A3}5 off", "\u{00A3}10 off", "A free treat"]
let rewardPlaceholder = "e.g. \u{00A3}5 off your next visit"

// MARK: - API

extension APIClient {
    private struct ProgrammeResponse: Decodable { let programme: LoyaltyProgramme? }
    private struct SegmentsResponse: Decodable { let segments: LoyaltySegments }
    private struct CampaignsResponse: Decodable { let campaigns: [LoyaltyCampaign] }
    private struct AutomationResponse: Decodable { let automation: LoyaltyAutomation }
    private struct ActivityResponse: Decodable { let activity: [LoyaltyActivity] }
    private struct ActiveBody: Encodable { let isActive: Bool }
    private struct SwitchBody: Encodable { let stampsEnabled: Bool }
    private struct SwitchRefusal: Decodable { let error: String }
    private struct StampBody: Encodable { let force: Bool }
    private struct StampResponse: Decodable { let visitCount: Int }
    private struct StampRefusal: Decodable { let error: String; let lastStampAt: String?; let cooldown: String? }
    private struct RedeemBody: Encodable { let rewardDefinitionId: String; let requestId: String }
    private struct RedeemResponse: Decodable { let status: String }
    private struct RemoveRewardBody: Encodable { let id: String }
    private struct UploadResponse: Decodable { let url: String }

    private func inCurrentLocation<Body: Encodable>(_ body: Body) async throws -> LocationScoped<Body> {
        LocationScoped(locationId: try await currentLocationId(), body: body)
    }

    func loyaltyProgramme() async throws -> LoyaltyProgramme? {
        let response: ProgrammeResponse = try await get("/api/loyalty/programme")
        return response.programme
    }

    /// Saves the whole card, extra rewards included. Stamps stay on or off as they are; a new card starts on.
    func saveLoyaltyCard(_ body: LoyaltyCardBody) async throws {
        try await send("/api/loyalty/programme", method: .put, body: try await inCurrentLocation(body))
    }

    /// Turns stamps on or off, and nothing else: joining stays open. Asking for what it already is changes
    /// nothing, so it can be sent again after a lost answer.
    func setStamps(on: Bool) async throws -> LoyaltySwitchResult {
        do {
            return .switched(try await put("/api/loyalty/programme/stamps", body: try await inCurrentLocation(SwitchBody(stampsEnabled: on))))
        } catch let error as APIError where error.statusCode == 409 {
            switch error.details(SwitchRefusal.self)?.error {
            case "no_reward": return .noReward
            case "too_soon":
                guard let now = error.details(LoyaltyStampsSwitch.self) else { throw error }
                return .tooSoon(now)
            default: throw error
            }
        }
    }

    /// Lets customers join again with a pass that has no stamp card. Turning stamps on does it for the others.
    func openLoyaltyPass() async throws {
        try await send("/api/loyalty/programme", method: .put, body: try await inCurrentLocation(ActiveBody(isActive: true)))
    }

    /// Removes an extra reward. Anyone who has already earned it can still use it.
    func removeReward(_ id: String) async throws {
        do {
            try await send("/api/loyalty/programme/tiers", method: .delete, body: try await inCurrentLocation(RemoveRewardBody(id: id)))
        } catch let error as APIError where error.statusCode == 404 {
            // already gone
        }
    }

    func loyaltyInsights(period: String) async throws -> LoyaltyInsightsResponse {
        try await get(queryPath("/api/loyalty/insights", [("period", period)]))
    }

    func loyaltyCustomers(search: String, offersOnly: Bool, page: Int = 1, limit: Int = 50) async throws -> LoyaltyCustomersResponse {
        try await get(queryPath("/api/loyalty/customers", [
            ("search", search.nilIfBlank),
            ("offersOnly", offersOnly ? "true" : nil),
            ("page", String(page)),
            ("limit", String(limit)),
        ]))
    }

    /// The newest first, at this location.
    func loyaltyActivity(limit: Int) async throws -> [LoyaltyActivity] {
        let response: ActivityResponse = try await get(queryPath("/api/loyalty/activity", [("limit", String(limit))]))
        return response.activity
    }

    func loyaltyCustomer(_ customerId: String) async throws -> LoyaltyCustomerDetail {
        try await get("/api/loyalty/customers/\(customerId)/history")
    }

    /// `anyway`: although it's sooner than the stamp frequency. The route can't tell a repeat, so after a lost
    /// connection load the customer and look at their stamps; never send it again by itself.
    func stampCustomer(_ customerId: String, anyway: Bool) async throws -> LoyaltyStampResult {
        do {
            let response: StampResponse = try await post("/api/loyalty/customers/\(customerId)/stamp",
                                                         body: try await inCurrentLocation(StampBody(force: anyway)))
            return .added(visitCount: response.visitCount)
        } catch let error as APIError where error.statusCode == 422 {
            guard let refusal = error.details(StampRefusal.self) else { throw error }
            return refusal.error == "cooldown" ? .tooSoon(last: refusal.lastStampAt, frequency: .init(cooldown: refusal.cooldown)) : .refused(code: refusal.error)
        }
    }

    /// Uses one reward; it can't be undone. Keep `requestId` when trying again after a lost connection: the
    /// server uses the reward once for each.
    func redeemReward(_ rewardId: String, customerId: String, requestId: String) async throws -> LoyaltyRedeemResult {
        let response: RedeemResponse = try await post("/api/loyalty/customers/\(customerId)/redeem", body: try await inCurrentLocation(
            RedeemBody(rewardDefinitionId: rewardId, requestId: requestId)))
        switch response.status {
        case "ok", "duplicate": return .used
        case "none_available": return .noneReady
        case "reward_not_found": return .removed
        default: throw APIError.invalidResponse
        }
    }

    func deleteLoyaltyCustomer(_ customerId: String) async throws {
        try await send("/api/loyalty/customers/\(customerId)", method: .delete)
    }

    func loyaltySegments() async throws -> LoyaltySegments {
        let response: SegmentsResponse = try await get("/api/loyalty/segments")
        return response.segments
    }

    func saveLoyaltySegments(_ segments: LoyaltySegments) async throws {
        try await send("/api/loyalty/segments", method: .put, body: try await inCurrentLocation(segments))
    }

    func campaignCounts(segment: String) async throws -> CampaignCountsResponse {
        // `counts` is a bare flag in the RN query string.
        try await get("/api/loyalty/campaigns?counts&segment=\(segment.queryEncoded)")
    }

    func campaigns() async throws -> [LoyaltyCampaign] {
        let response: CampaignsResponse = try await get("/api/loyalty/campaigns")
        return response.campaigns
    }

    func createCampaign(_ body: CreateCampaignBody) async throws {
        try await send("/api/loyalty/campaigns", method: .post, body: try await inCurrentLocation(body))
    }

    func automations() async throws -> LoyaltyAutomations {
        try await get("/api/loyalty/automations")
    }

    /// Returns the automation as it's now saved.
    func saveAutomation(_ update: AutomationUpdate) async throws -> LoyaltyAutomation {
        let response: AutomationResponse = try await put("/api/loyalty/automations", body: try await inCurrentLocation(update))
        return response.automation
    }

    func switchAutomation(_ type: AutomationType, on: Bool) async throws -> LoyaltyAutomation {
        try await saveAutomation(AutomationUpdate(automationType: type.rawValue, isEnabled: on))
    }

    /// Emails the owner's own account address. `update` carries what isn't saved yet.
    func sendAutomationTest(_ update: AutomationUpdate) async throws {
        var body = update
        body.isEnabled = nil
        body.timingHours = nil
        try await send("/api/loyalty/send-preview-email", method: .post, body: try await inCurrentLocation(body))
    }

    /// Uploads a logo or cover via `/api/branding/upload` and returns its URL. The card's logo is a PNG: a JPEG
    /// has no transparency.
    func uploadBrandingImage(_ data: Data, type: String, isPNG: Bool = false) async throws -> String {
        let response: UploadResponse = try await upload(
            "/api/branding/upload", fileData: data, fileName: "\(type).\(isPNG ? "png" : "jpg")",
            mimeType: isPNG ? "image/png" : "image/jpeg", fields: ["type": type]
        )
        return response.url
    }
}
