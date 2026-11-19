import Foundation

/// Feature entitlement types — mirrors types/features.ts.
/// Must stay in sync with the backend source of truth.

// MARK: - Subscription tiers

enum SubscriptionTier: String, Codable {
    // Legacy
    case booking, essential, pro, business
    // New plans
    case linxwell, linxwellAi = "linxwell_ai", linxwellAiPlus = "linxwell_ai_plus"
    // Standalone
    case tap
}

// MARK: - Subscription status

enum SubscriptionStatus: String, Codable {
    case active, trialing, pastDue = "past_due", paused, suspended
    case canceled, incomplete, incompleteExpired = "incomplete_expired", unpaid
}

// MARK: - Feature keys

enum FeatureKey: String, Codable, Hashable {
    // Booking tier / Linxwell base
    case coreCalendar = "core_calendar"
    case staffManagement = "staff_management"
    case bookingSms = "booking_sms"
    case depositCollection = "deposit_collection"
    case noShowManagement = "no_show_management"
    case basicAnalytics = "basic_analytics"
    case bookingEmbed = "booking_embed"
    // Essential tier
    case aiPhone = "ai_phone"
    case callerBlacklist = "caller_blacklist"
    case voicemailToEmail = "voicemail_to_email"
    // Pro tier
    case discounts
    case waitlist
    case consultationForms = "consultation_forms"
    case reviewRequests = "review_requests"
    case callRecordings = "call_recordings"
    case customAiGreeting = "custom_ai_greeting"
    case fullAnalytics = "full_analytics"
    case subscriptionPause = "subscription_pause"
    // Business tier
    case marketingSms = "marketing_sms"
    case analyticsExport = "analytics_export"
    case prioritySupport = "priority_support"
    // Linxwell plan
    case loyaltyCards = "loyalty_cards"
    case emailSmsNotifications = "email_sms_notifications"
    // Linxwell AI plan
    case customerMemory = "customer_memory"
    case simultaneousCalls = "simultaneous_calls"
    case callTransfer = "call_transfer"
    case twentyFourSevenAnswering = "24_7_answering"
}

// MARK: - API response

/// Decoded with `.convertFromSnakeCase` — camelCase properties match
/// `subscription_status`, `is_trialing`, `has_subscription`.
/// Unknown feature keys / tiers are dropped rather than failing the decode.
struct TenantFeaturesResponse: Decodable {
    let features: [FeatureKey]
    let tier: SubscriptionTier?
    let subscriptionStatus: SubscriptionStatus?
    let addons: [String]
    let isTrialing: Bool
    let hasSubscription: Bool

    enum CodingKeys: String, CodingKey {
        case features, tier, addons, subscriptionStatus, isTrialing, hasSubscription
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        features = (try c.decodeIfPresent([String].self, forKey: .features) ?? []).compactMap(FeatureKey.init(rawValue:))
        tier = (try? c.decodeIfPresent(String.self, forKey: .tier)).flatMap { $0 }.flatMap(SubscriptionTier.init(rawValue:))
        subscriptionStatus = (try? c.decodeIfPresent(String.self, forKey: .subscriptionStatus)).flatMap { $0 }.flatMap(SubscriptionStatus.init(rawValue:))
        addons = try c.decodeIfPresent([String].self, forKey: .addons) ?? []
        isTrialing = try c.decodeIfPresent(Bool.self, forKey: .isTrialing) ?? false
        hasSubscription = try c.decodeIfPresent(Bool.self, forKey: .hasSubscription) ?? false
    }
}
