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
    var isActive: Bool
    var autoEarnEnabled: Bool?
    var cooldown: String?
    var showNearby: Bool?
    var passAppearance: PassAppearance?
    var termsLocked: Bool?
    var reward: LoyaltyReward?
    var rewardTiers: [LoyaltyRewardTier]?
}

/// Full PUT body for `/api/loyalty/programme`. The API replaces every field and resets
/// the ones left out, so start from the loaded programme and change only what was edited.
struct ProgrammeSaveBody: Encodable {
    var name: String
    var description: String?
    var isActive: Bool
    var autoEarnEnabled: Bool
    var rewardType: String
    var rewardValue: Double
    var visitsRequired: Int
    var rewardName: String
    var minSpendPence: Int
    var cooldown: String?
    var showNearby: Bool?
    var passAppearance: PassAppearance?

    /// `programme` as it is, or the defaults for a new one.
    init(_ programme: LoyaltyProgramme?, isActive: Bool) {
        name = programme?.name.nilIfBlank ?? "Rewards"
        description = programme?.description
        self.isActive = isActive
        autoEarnEnabled = programme?.autoEarnEnabled ?? true
        rewardType = programme?.reward?.rewardType ?? "CUSTOM"
        rewardValue = programme?.reward?.rewardValue ?? 0
        visitsRequired = programme?.reward?.visitsRequired ?? 10
        rewardName = programme?.reward?.rewardName?.nilIfBlank ?? "Reward"
        minSpendPence = programme?.reward?.minSpendPence ?? 0
        cooldown = programme?.cooldown
        showNearby = programme?.showNearby
        passAppearance = programme?.passAppearance
    }

    /// The app edits rewards as text. An unchanged name keeps a discount a discount;
    /// a new name makes it a custom reward.
    mutating func rename(reward newName: String) {
        guard newName != rewardName else { return }
        rewardName = newName
        rewardType = "CUSTOM"
        rewardValue = 0
    }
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

struct LoyaltyInsightsResponse: Decodable {
    var stats: LoyaltyInsightsStats
    var timeseries: [TimeseriesPoint]?
    var stampsTimeseries: [TimeseriesPoint]?
    var rewardsTimeseries: [TimeseriesPoint]?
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
    var visitCount: Int?
    var joinedAt: String?
    var createdAt: String?
    var lastStampAt: String?
    var firstName: String?
    var email: String?
    var marketingOptIn: Bool?
    var customers: Contact?

    var displayFirstName: String { firstName?.nilIfBlank ?? customers?.firstName ?? "" }
    var displayEmail: String { email?.nilIfBlank ?? customers?.email ?? "" }
    var displayName: String {
        [displayFirstName, customers?.lastName ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

struct LoyaltyCustomersResponse: Decodable {
    var customers: [LoyaltyCustomer]
    var total: Int?
    var maxVisits: Int?
}

/// Data passed to the detail screen (RN passes these as route params).
struct LoyaltyCustomerSummary: Hashable {
    var customerId: String
    var firstName: String
    var email: String
    var visitCount: Int
    var marketingOptIn: Bool
    var status: String
    var createdAt: String?
    var lastStampAt: String?
    var maxVisits: Int

    init(_ customer: LoyaltyCustomer, maxVisits: Int) {
        customerId = customer.customerId?.nilIfBlank ?? customer.id
        firstName = customer.displayFirstName
        email = customer.displayEmail
        visitCount = customer.visitCount ?? 0
        marketingOptIn = customer.marketingOptIn ?? customer.customers?.marketingOptIn ?? false
        status = customer.status ?? ""
        createdAt = customer.joinedAt ?? customer.createdAt
        lastStampAt = customer.lastStampAt?.nilIfBlank
        self.maxVisits = max(maxVisits, 1)
    }
}

struct LoyaltyHistoryEntry: Decodable, Hashable {
    var type: String
    var actor: String?
    var date: String
}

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
    var hasValidDays: Bool { self == .welcome || self == .birthday }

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

    var defaultSubject: String {
        switch self {
        case .welcome: "Welcome to {business}"
        case .birthday: "A birthday treat from {business}"
        case .winback: "We\u{2019}ve missed you at {business}"
        case .review: "Glad you enjoyed {business}"
        }
    }
}

struct LoyaltyAutomation: Decodable, Identifiable, Hashable {
    var id: String
    var automationType: String
    var isEnabled: Bool
    var timingHours: Int?
    var validDays: Int?
    var subjectLine: String?
    var rewardText: String?
}

struct SaveAutomationBody: Encodable {
    var automationType: String
    var isEnabled: Bool
    var timingHours: Int?
    var validDays: Int?
    var subjectLine: String?
    var rewardText: String?
}

extension SaveAutomationBody {
    /// Switches an automation on or off. The server resets every field left out, so the
    /// saved wording and timing go along; one never saved gets its type's defaults.
    init(_ type: AutomationType, saved: LoyaltyAutomation?, isEnabled: Bool) {
        self.init(automationType: type.rawValue, isEnabled: isEnabled,
                  timingHours: saved?.timingHours ?? type.timingDefault,
                  validDays: saved?.validDays ?? type.validDaysDefault,
                  subjectLine: saved?.subjectLine, rewardText: saved?.rewardText)
    }
}

/// Quick-pick reward texts shared by campaigns and automations.
let rewardSuggestions = ["Free coffee", "20% off your next order", "Free pastry", "\u{00A3}1 coffee"]

// MARK: - API

extension APIClient {
    private struct ProgrammeResponse: Decodable { let programme: LoyaltyProgramme? }
    private struct SegmentsResponse: Decodable { let segments: LoyaltySegments }
    private struct CampaignsResponse: Decodable { let campaigns: [LoyaltyCampaign] }
    private struct AutomationsResponse: Decodable { let automations: [LoyaltyAutomation] }
    private struct HistoryResponse: Decodable { let history: [LoyaltyHistoryEntry] }
    private struct StampResponse: Decodable { let visitCount: Int }
    private struct RewardBody: Encodable { let rewardText: String; let validDays: Int }
    private struct PreviewEmailBody: Encodable { let automationType: String }
    private struct TierBody: Encodable {
        let programId: String
        let sortOrder: Int
        var rewardName: String?
        var rewardType: String?
        var rewardValue: Double?
        var visitsRequired: Int?
        var minSpendPence: Int?
    }
    private struct ProgrammeSaveResponse: Decodable {
        struct Saved: Decodable { let id: String? }
        let programme: Saved?
    }
    private struct UploadResponse: Decodable { let url: String }

    private func inCurrentLocation<Body: Encodable>(_ body: Body) async throws -> LocationScoped<Body> {
        LocationScoped(locationId: try await currentLocationId(), body: body)
    }

    func loyaltyProgramme() async throws -> LoyaltyProgramme? {
        let response: ProgrammeResponse = try await get("/api/loyalty/programme")
        return response.programme
    }

    /// Saves the programme and returns its id (new programmes get one from the server).
    @discardableResult
    func saveLoyaltyProgramme(_ body: ProgrammeSaveBody) async throws -> String? {
        do {
            let response: ProgrammeSaveResponse = try await put("/api/loyalty/programme", body: try await inCurrentLocation(body))
            return response.programme?.id
        } catch APIError.decoding {
            // Saved, but the response carried no programme payload.
            return nil
        }
    }

    /// `saved` is the tier as loaded: an unchanged name keeps its discount (see `rename(reward:)`).
    func addRewardTier(programId: String, tier: LoyaltyRewardTier, saved: LoyaltyRewardTier?) async throws {
        let name = tier.rewardName.trimmed
        let keepsReward = saved?.rewardName.trimmed == name
        try await send("/api/loyalty/programme/tiers", method: .post, body: TierBody(
            programId: programId, sortOrder: tier.sortOrder, rewardName: name,
            rewardType: (keepsReward ? saved?.rewardType : nil) ?? "CUSTOM",
            rewardValue: (keepsReward ? saved?.rewardValue : nil) ?? 0,
            visitsRequired: tier.visitsRequired, minSpendPence: saved?.minSpendPence ?? 0
        ))
    }

    func deleteRewardTier(programId: String, sortOrder: Int) async throws {
        // DELETE with a JSON body, as the RN app sends it.
        try await send("/api/loyalty/programme/tiers", method: .delete, body: TierBody(programId: programId, sortOrder: sortOrder))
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

    func loyaltyHistory(customerId: String) async throws -> [LoyaltyHistoryEntry] {
        let response: HistoryResponse = try await get("/api/loyalty/customers/\(customerId)/history")
        return response.history
    }

    func stampCustomer(_ customerId: String) async throws -> Int {
        let response: StampResponse = try await post("/api/loyalty/customers/\(customerId)/stamp", body: try await inCurrentLocation(EmptyBody()))
        return response.visitCount
    }

    func sendReward(customerId: String, rewardText: String, validDays: Int) async throws {
        try await send("/api/loyalty/customers/\(customerId)/reward", method: .post,
                       body: RewardBody(rewardText: rewardText, validDays: validDays))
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

    func automations() async throws -> [LoyaltyAutomation] {
        let response: AutomationsResponse = try await get("/api/loyalty/automations")
        return response.automations
    }

    func toggleAutomation(_ type: AutomationType, isEnabled: Bool) async throws {
        // Read first: the list on screen may be older than an edit made on the web.
        let saved = try await automations().first { $0.automationType == type.rawValue }
        try await saveAutomation(SaveAutomationBody(type, saved: saved, isEnabled: isEnabled))
    }

    func saveAutomation(_ body: SaveAutomationBody) async throws {
        try await send("/api/loyalty/automations", method: .put, body: try await inCurrentLocation(body))
    }

    func sendAutomationPreview(_ type: AutomationType) async throws {
        try await send("/api/loyalty/send-preview-email", method: .post, body: PreviewEmailBody(automationType: type.rawValue))
    }

    /// Uploads a pass logo / cover via `/api/branding/upload` and returns its URL.
    func uploadBrandingImage(_ data: Data, type: String) async throws -> String {
        let response: UploadResponse = try await upload(
            "/api/branding/upload", fileData: data, fileName: "\(type).jpg",
            mimeType: "image/jpeg", fields: ["type": type]
        )
        return response.url
    }
}
