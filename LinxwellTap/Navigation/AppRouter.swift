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
    var addLocation: AddLocationRequest?
    /// Just created, to switch to once the form has closed.
    var createdLocationId: String?

    // MARK: Switching location

    /// Picked while a screen has unsaved edits: waiting for the user to confirm.
    var pendingLocationId: String?
    @ObservationIgnored private var edits: [WeakEdits] = []

    private struct WeakEdits { weak var value: UnsavedEdits? }

    func track(_ screen: UnsavedEdits) {
        edits.removeAll { $0.value == nil || $0.value === screen }
        edits.append(WeakEdits(value: screen))
    }

    /// Editing screens are always pushed, so with every stack at its root there is nothing to lose.
    var hasUnsavedEdits: Bool {
        !(servicesPath.isEmpty && loyaltyPath.isEmpty && profilePath.isEmpty)
            && edits.contains { $0.value?.exist == true }
    }

    /// Returns whether it switched. If not, the user is being asked about unsaved edits.
    @discardableResult
    func switchLocation(to id: String, session: SessionStore) -> Bool {
        guard id != session.currentLocationId else { return true }
        if hasUnsavedEdits {
            pendingLocationId = id
            return false
        }
        session.selectLocation(id)
        return true
    }

    /// Closes screens that show or edit one location. A form left open would otherwise save the
    /// old location's settings onto the new one.
    func closeLocationScreens() {
        feedbackPath = []
        servicesPath = []
        loyaltyPath = []
        if let first = profilePath.firstIndex(where: \.belongsToLocation) {
            profilePath.removeSubrange(first...)
        }
    }

    /// Switches to the Profile tab and pushes `route` on a fresh stack.
    func openProfile(_ route: ProfileRoute) {
        selectedTab = .profile
        profilePath = [route]
    }

    /// Opens My business on top of a screen with unsaved edits, rather than discarding them.
    func openMyBusiness() {
        selectedTab = .profile
        if let index = profilePath.firstIndex(of: .myBusiness) {
            profilePath.removeSubrange((index + 1)...)
        } else if hasUnsavedEdits {
            profilePath.append(.myBusiness)
        } else {
            profilePath = [.myBusiness]
        }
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
        addLocation = nil
        createdLocationId = nil
        pendingLocationId = nil
    }
}

/// Opens the add form. `businessId` is preselected.
struct AddLocationRequest: Identifiable {
    let id = UUID()
    var businessId: String?
}
