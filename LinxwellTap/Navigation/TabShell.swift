import SwiftUI

/// Main tab navigator — 5 tabs matching the React Native app,
/// plus the root-level scanner / device-pair / preview modals.
struct TabShell: View {
    @State private var router: AppRouter
    @Environment(SessionStore.self) private var session
    @Environment(LocationStore.self) private var locations
    @Environment(PageLiveStore.self) private var pageLive
    @Environment(\.scenePhase) private var scenePhase

    init(router: AppRouter = AppRouter()) {
        _router = State(initialValue: router)
    }

    var body: some View {
        @Bindable var pageLive = pageLive
        VStack(spacing: 0) {
            PageLiveBanner()
            TabView(selection: $router.selectedTab) {
                ForEach(Tab.allCases) { tab in
                    tab.rootView
                        .tabItem {
                            Label(tab.title, systemImage: tab.systemImage)
                        }
                        .tag(tab)
                }
            }
        }
        .errorAlert($pageLive.errorMessage)
        .task(id: "\(session.tenantId ?? "")|\(session.currentLocationId ?? "")") { await pageLive.load() }
        .tint(Theme.brandBlue)
        .fullScreenCover(isPresented: $router.isScannerPresented) {
            QRScannerView()
        }
        .sheet(isPresented: $router.isDevicePairPresented) {
            DevicePairView()
        }
        .sheet(isPresented: $router.isPreviewPresented) {
            PagePreviewView()
        }
        .sheet(item: $router.addLocation, onDismiss: openCreatedLocation) { request in
            AddLocationSheet(businessId: request.businessId)
        }
        .confirmationDialog(
            t("tapMobile.businessSwitcher.unsavedTitle", default: "Switch location?"),
            isPresented: Binding(get: { router.pendingLocationId != nil }, set: { if !$0 { router.pendingLocationId = nil } }),
            titleVisibility: .visible, presenting: router.pendingLocationId
        ) { id in
            Button(t("tapMobile.businessSwitcher.unsavedConfirm", default: "Discard changes and switch"), role: .destructive) {
                session.selectLocation(id)
            }
            Button(t("mobile.common.cancel"), role: .cancel) {}
        } message: { _ in
            Text(t("tapMobile.businessSwitcher.unsavedBody", default: "You have unsaved changes. They will be lost if you switch."))
        }
        .sensoryFeedback(.selection, trigger: session.locationRevision) { _, _ in session.currentLocationId != nil }
        .task(id: "\(session.tenantId ?? "")|\(session.guestToken ?? "")") {
            locations.clear()
            await locations.load()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, locations.hasLoaded else { return }
            Task {
                await locations.load()
                await pageLive.load()
            }
        }
        .onChange(of: session.locationRevision) { _, _ in router.closeLocationScreens() }
        .onChange(of: session.generation) { _, _ in router.reset() }
        // Last, so the sheets above get it too: without it, a sheet that uses the router crashes.
        .environment(router)
    }
}

private extension TabShell {
    func openCreatedLocation() {
        guard let id = router.createdLocationId else { return }
        router.createdLocationId = nil
        router.switchLocation(to: id, session: session)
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
