import SwiftUI

/// Main tab navigator — 5 tabs matching the React Native app,
/// plus the root-level scanner / device-pair / preview modals.
struct TabShell: View {
    @State private var router = AppRouter()
    @Environment(SessionStore.self) private var session

    var body: some View {
        TabView(selection: $router.selectedTab) {
            ForEach(Tab.allCases) { tab in
                tab.rootView
                    .tabItem {
                        Label(tab.title, systemImage: tab.systemImage)
                    }
                    .tag(tab)
            }
        }
        .tint(Theme.brandBlue)
        .environment(router)
        .fullScreenCover(isPresented: $router.isScannerPresented) {
            QRScannerView()
        }
        .sheet(isPresented: $router.isDevicePairPresented) {
            DevicePairView()
        }
        .sheet(isPresented: $router.isPreviewPresented) {
            PagePreviewView()
        }
        .onChange(of: session.generation) { _, _ in router.reset() }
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
        case .feedback: t("mobile.drawerNav.tapFeedback")
        case .services: t("mobile.drawerNav.services")
        case .loyalty: t("mobile.drawerNav.tapLoyalty")
        case .shop: t("mobile.drawerNav.tapShop")
        case .profile: t("mobile.drawerNav.tapAccount")
        }
    }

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
