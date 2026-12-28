import SwiftUI

/// Loyalty tab navigation — dashboard with nested destinations.
struct LoyaltyNavigationStack: View {
    @Environment(AppRouter.self) private var router
    @Environment(SessionStore.self) private var session

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.loyaltyPath) {
            LoyaltyDashboardView()
                .id(session.locationRevision)
                .navigationDestination(for: LoyaltyRoute.self) { route in
                    switch route {
                    case .customers:
                        LoyaltyCustomersView()
                    case .customerDetail(let customer):
                        LoyaltyCustomerDetailView(customer: customer)
                    case .customerSettings:
                        LoyaltyCustomerSettingsView()
                    case .insights:
                        LoyaltyInsightsView()
                    case .stampCard:
                        LoyaltyCardView()
                    case .rewardsPass:
                        LoyaltyCardView(stampCard: false)
                    case .campaigns:
                        LoyaltyCampaignsView()
                    case .automations:
                        LoyaltyAutomationsView()
                    case .automationDetail(let type):
                        LoyaltyAutomationDetailView(automationType: type)
                    }
                }
        }
    }
}

enum LoyaltyRoute: Hashable {
    case customers
    case customerDetail(LoyaltyCustomerSummary)
    case customerSettings
    case insights
    case stampCard
    /// The pass without a stamp card: a new one, or the look of one that has none.
    case rewardsPass
    case campaigns
    case automations
    case automationDetail(type: AutomationType)
}
