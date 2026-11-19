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
                    case .locations:
                        LocationsView()
                    case .addLocation:
                        AddLocationView()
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
    case locations
    case addLocation
    case reviews
    case reviewDetail(ReviewItem)
    case reviewInbox
    case settings
    case deleteAccount
    case team
    case support
    case wifi
}
