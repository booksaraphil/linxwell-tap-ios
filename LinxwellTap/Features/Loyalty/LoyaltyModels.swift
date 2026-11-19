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

/// Full PUT body for `/api/loyalty/programme` — the API requires every field,
/// so toggles re-send the existing programme with one field changed.
struct ProgrammeSaveBody: Encodable {
    var name: String
    var isActive: Bool
    var autoEarnEnabled: Bool
    var rewardType: String
    var rewardValue: Double
    var visitsRequired: Int
    var rewardName: String
    var cooldown: String?
    var showNearby: Bool?
    var passAppearance: PassAppearance?

    /// Re-sends `programme` as-is (RN `useToggleActive`).
    init(_ programme: LoyaltyProgramme, isActive: Bool) {
        name = programme.name
        self.isActive = isActive
        autoEarnEnabled = programme.autoEarnEnabled ?? true
        rewardType = programme.reward?.rewardType ?? "CUSTOM"
        rewardValue = programme.reward?.rewardValue ?? 0
        visitsRequired = programme.reward?.visitsRequired ?? 10
        rewardName = programme.reward?.rewardName?.nilIfBlank ?? "Reward"
        cooldown = programme.cooldown
        showNearby = programme.showNearby
        passAppearance = programme.passAppearance
    }

    init(name: String, rewardType: String, rewardValue: Double, visitsRequired: Int, rewardName: String,
         cooldown: String?, showNearby: Bool, passAppearance: PassAppearance) {
        self.name = name
        isActive = true
        autoEarnEnabled = true
        self.rewardType = rewardType
        self.rewardValue = rewardValue
        self.visitsRequired = visitsRequired
        self.rewardName = rewardName
        self.cooldown = cooldown
        self.showNearby = showNearby
        self.passAppearance = passAppearance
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
        createdAt = customer.createdAt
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
    private struct ToggleAutomationBody: Encodable { let automationType: String; let isEnabled: Bool }
    private struct PreviewEmailBody: Encodable { let automationType: String }
    private struct TierBody: Encodable {
        let programId: String
        let sortOrder: Int
        var rewardName: String?
        var rewardType: String?
        var rewardValue: Double?
        var visitsRequired: Int?
    }
    private struct ProgrammeSaveResponse: Decodable {
        struct Saved: Decodable { let id: String? }
        let programme: Saved?
    }
    private struct UploadResponse: Decodable { let url: String }

    func loyaltyProgramme() async throws -> LoyaltyProgramme? {
        let response: ProgrammeResponse = try await get("/api/loyalty/programme")
        return response.programme
    }

    /// Saves the programme and returns its id (new programmes get one from the server).
    @discardableResult
    func saveLoyaltyProgramme(_ body: ProgrammeSaveBody) async throws -> String? {
        do {
            let response: ProgrammeSaveResponse = try await put("/api/loyalty/programme", body: body)
            return response.programme?.id
        } catch APIError.decoding {
            // Saved, but the response carried no programme payload.
            return nil
        }
    }

    func addRewardTier(programId: String, tier: LoyaltyRewardTier) async throws {
        try await send("/api/loyalty/programme/tiers", method: .post, body: TierBody(
            programId: programId, sortOrder: tier.sortOrder, rewardName: tier.rewardName.trimmed,
            rewardType: "CUSTOM", rewardValue: 0, visitsRequired: tier.visitsRequired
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
        let response: StampResponse = try await post("/api/loyalty/customers/\(customerId)/stamp", body: EmptyBody())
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
        try await send("/api/loyalty/segments", method: .put, body: segments)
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
        try await send("/api/loyalty/campaigns", method: .post, body: body)
    }

    func automations() async throws -> [LoyaltyAutomation] {
        let response: AutomationsResponse = try await get("/api/loyalty/automations")
        return response.automations
    }

    func toggleAutomation(_ type: AutomationType, isEnabled: Bool) async throws {
        try await send("/api/loyalty/automations", method: .put,
                       body: ToggleAutomationBody(automationType: type.rawValue, isEnabled: isEnabled))
    }

    func saveAutomation(_ body: SaveAutomationBody) async throws {
        try await send("/api/loyalty/automations", method: .put, body: body)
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
