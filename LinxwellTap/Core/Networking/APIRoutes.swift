import Foundation

/// API route constants — mirrors routes.ts from the React Native app.
/// Only actively used endpoints are included (not Sprint 2+ placeholders).
enum APIRoutes {

    // MARK: - Dashboard
    enum Home {
        static let stats = "/api/home/stats"
        static let activity = "/api/home/activity"
    }

    // MARK: - Feedback
    enum Feedback {
        static let list = "/api/feedback"
        static func detail(_ id: String) -> String { "/api/feedback/\(id)" }
        static let insights = "/api/feedback/insights"
    }

    // MARK: - Page Config / Branding
    enum PageConfig {
        static let config = "/api/tap/page-config"
    }

    enum PageLive {
        static let status = "/api/page-live"
    }

    // MARK: - Devices
    enum Devices {
        static let list = "/api/devices"
        static func detail(_ publicId: String) -> String { "/api/devices/\(publicId)" }
    }

    // MARK: - Locations
    enum Locations {
        static let list = "/api/locations"
        static func detail(_ id: String) -> String { "/api/locations/\(id)" }
    }

    // MARK: - Businesses
    enum Businesses {
        static let list = "/api/businesses"
        static func detail(_ id: String) -> String { "/api/businesses/\(id)" }
    }

    // MARK: - Loyalty
    enum Loyalty {
        static let programme = "/api/loyalty/programme"
        static let customers = "/api/loyalty/customers"
        static func customerStamp(_ id: String) -> String { "/api/loyalty/customers/\(id)/stamp" }
        static func customerReward(_ id: String) -> String { "/api/loyalty/customers/\(id)/reward" }
        static func customerHistory(_ id: String) -> String { "/api/loyalty/customers/\(id)/history" }
        static let insights = "/api/loyalty/insights"
        static let segments = "/api/loyalty/segments"
        static let campaigns = "/api/loyalty/campaigns"
        static let automations = "/api/loyalty/automations"
        static let schemes = "/api/loyalty/schemes"
    }

    // MARK: - Reviews
    enum Reviews {
        static let list = "/api/reviews"
    }

    // MARK: - Scanner
    enum Scanner {
        static let scan = "/api/scanner/scan"
        static let award = "/api/scanner/award"
        static let redeem = "/api/scanner/redeem"
        static let pair = "/api/scanner/pair"
        static let mobilePair = "/api/scanner/mobile-pair"
    }

    // MARK: - Shop
    enum Shop {
        static let products = "/api/shop/products"
        static let orders = "/api/shop/orders"
        static let checkout = "/api/shop/checkout"
        static let promo = "/api/shop/promo"
        static let restockNotify = "/api/shop/restock-notify"
    }

    // MARK: - Team
    enum Team {
        static let invites = "/api/team/invites"
    }

    // MARK: - Push Notifications
    enum Push {
        static let token = "/api/mobile/push-token"
    }

    // MARK: - Features / Billing
    enum Tenant {
        static let features = "/api/tenant/features"
    }

    enum Billing {
        static let checkoutSession = "/api/billing/create-checkout-session"
        static let portalSession = "/api/billing/create-portal-session"
    }

    // MARK: - Support
    enum Support {
        static let tickets = "/api/support/tickets"
        static func ticket(_ id: String) -> String { "\(tickets)/\(id)" }
        static func messages(_ id: String) -> String { "\(tickets)/\(id)/messages" }
    }

    // MARK: - Guest
    enum Guest {
        static let create = "/api/guest/create"
        static let session = "/api/guest/session"
        static let claim = "/api/guest/claim"
    }

    // MARK: - Onboarding
    enum Onboarding {
        static let provision = "/api/onboarding/provision"
    }

    // MARK: - Account
    enum Account {
        static let delete = "/api/account/delete"
    }

    // MARK: - Services
    enum Services {
        static let menus = "/api/tap/page-config" // service menus are part of page config
    }
}
