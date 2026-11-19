import SwiftUI
import Observation

/// App-wide navigation state: selected tab, per-tab stacks and global modals.
///
/// Mirrors expo-router's ability to `router.navigate('/design')` from any tab
/// and to present the root-level `scanner`, `device-pair` and `preview` modals.
@Observable
final class AppRouter {
    var selectedTab: Tab = .feedback

    var feedbackPath: [FeedbackRoute] = []
    var servicesPath: [ServicesRoute] = []
    var loyaltyPath: [LoyaltyRoute] = []
    var shopPath: [ShopRoute] = []
    var profilePath: [ProfileRoute] = []

    // Root-level modals
    var isScannerPresented = false
    var isDevicePairPresented = false
    var isPreviewPresented = false

    /// Switches to the Profile tab and pushes `route` on a fresh stack.
    func openProfile(_ route: ProfileRoute) {
        selectedTab = .profile
        profilePath = [route]
    }

    func openLoyalty(_ route: LoyaltyRoute) {
        selectedTab = .loyalty
        loyaltyPath = [route]
    }

    func reset() {
        selectedTab = .feedback
        feedbackPath = []
        servicesPath = []
        loyaltyPath = []
        shopPath = []
        profilePath = []
    }
}
