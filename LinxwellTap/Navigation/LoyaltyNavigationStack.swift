import SwiftUI

/// Loyalty tab navigation — dashboard with nested destinations.
struct LoyaltyNavigationStack: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.loyaltyPath) {
            LoyaltyDashboardView()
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
                    case .rewards:
                        LoyaltyRewardsView()
                    case .stampCard:
                        LoyaltyStampCardView()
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
    case rewards
    case stampCard
    case campaigns
    case automations
    case automationDetail(type: AutomationType)
}
