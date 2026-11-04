import SwiftUI

/// Profile tab navigation — home dashboard with many nested screens.
struct ProfileNavigationStack: View {
    var body: some View {
        NavigationStack {
            ProfileHomeView()
                .navigationDestination(for: ProfileRoute.self) { route in
                    switch route {
                    case .profile:
                        ProfileEditView()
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
                    case .reviews:
                        ReviewsListView()
                    case .reviewDetail(let id):
                        ReviewDetailView(reviewId: id)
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
    case profile
    case design
    case devices
    case deviceDetail(publicId: String)
    case experiences
    case experienceLinks
    case locations
    case reviews
    case reviewDetail(id: String)
    case reviewInbox
    case settings
    case deleteAccount
    case team
    case support
    case wifi
}
