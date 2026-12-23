import SwiftUI

/// Profile tab navigation — profile root with nested settings screens.
struct ProfileNavigationStack: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.profilePath) {
            TapProfileView()
                .navigationDestination(for: ProfileRoute.self) { route in
                    switch route {
                    case .design:
                        DesignEditorView()
                    case .devices:
                        DevicesListView()
                    case .deviceDetail(let publicId):
                        DeviceDetailView(publicId: publicId)
                    case .experiences:
                        ExperiencesListView()
                    case .experienceLinks:
                        ExperienceLinksView()
                    case .myBusiness:
                        MyBusinessView()
                    case .business(let id):
                        BusinessDetailView(groupId: id)
                    case .reviews:
                        ReviewsListView()
                    case .reviewDetail(let review):
                        ReviewDetailView(review: review)
                    case .reviewInbox:
                        ReviewInboxView()
                    case .settings:
                        SettingsView()
                    case .deleteAccount:
                        DeleteAccountView()
                    case .team:
                        TeamView()
                    case .support:
                        SupportView()
                    case .wifi:
                        WifiSettingsView()
                    }
                }
        }
    }
}

enum ProfileRoute: Hashable {
    case design
    case devices
    case deviceDetail(publicId: String)
    case experiences
    case experienceLinks
    case myBusiness
    case business(id: String)
    case reviews
    case reviewDetail(ReviewItem)
    case reviewInbox
    case settings
    case deleteAccount
    case team
    case support
    case wifi

    /// Shows or edits the current location, so it can't stay open after a switch.
    var belongsToLocation: Bool {
        switch self {
        case .design, .devices, .deviceDetail, .experiences, .experienceLinks, .reviews, .wifi: true
        case .myBusiness, .business, .reviewDetail, .reviewInbox, .settings, .deleteAccount, .team, .support: false
        }
    }
}
