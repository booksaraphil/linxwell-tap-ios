import SwiftUI

/// Main tab navigator — 5 tabs matching the React Native app.
struct TabShell: View {
    @State private var selectedTab: Tab = .feedback

    var body: some View {
        TabView(selection: $selectedTab) {
            ForEach(Tab.allCases) { tab in
                tab.rootView
                    .tabItem {
                        Label(tab.title, systemImage: tab.systemImage)
                    }
                    .tag(tab)
            }
        }
        .tint(Theme.brandBlue)
    }
}

// MARK: - Tab definition

enum Tab: String, CaseIterable, Identifiable {
    case feedback
    case services
    case loyalty
    case shop
    case profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .feedback: "Feedback"
        case .services: "Services"
        case .loyalty: "Loyalty"
        case .shop: "Shop"
        case .profile: "Profile"
        }
    }

    /// SF Symbol names — replace with custom icons later if needed.
    var systemImage: String {
        switch self {
        case .feedback: "bubble.left.and.text.bubble.right"
        case .services: "list.bullet.rectangle"
        case .loyalty: "star.circle"
        case .shop: "bag"
        case .profile: "person.circle"
        }
    }

    @ViewBuilder
    var rootView: some View {
        switch self {
        case .feedback: FeedbackNavigationStack()
        case .services: ServicesNavigationStack()
        case .loyalty: LoyaltyNavigationStack()
        case .shop: ShopNavigationStack()
        case .profile: ProfileNavigationStack()
        }
    }
}
