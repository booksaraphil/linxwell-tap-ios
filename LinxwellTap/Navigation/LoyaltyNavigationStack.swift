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
        // Everything here belongs to one location. Close it on a switch, or a form left
        // open would save the old location's settings onto the new one.
        .onChange(of: session.locationRevision) { router.loyaltyPath = [] }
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
