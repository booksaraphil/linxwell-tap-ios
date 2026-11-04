import SwiftUI

/// Loyalty tab navigation — dashboard with nested destinations.
struct LoyaltyNavigationStack: View {
    var body: some View {
        NavigationStack {
            LoyaltyDashboardView()
                .navigationDestination(for: LoyaltyRoute.self) { route in
                    switch route {
                    case .customers:
                        LoyaltyCustomersView()
                    case .customerDetail(let id):
                        LoyaltyCustomerDetailView(customerId: id)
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
    case customerDetail(id: String)
    case customerSettings
    case insights
    case rewards
    case stampCard
    case campaigns
    case automations
    case automationDetail(type: String)
}
