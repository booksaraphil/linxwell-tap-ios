import SwiftUI

/// Feedback tab navigation — list → detail, insights.
struct FeedbackNavigationStack: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.feedbackPath) {
            FeedbackListView()
                .navigationDestination(for: FeedbackRoute.self) { route in
                    switch route {
                    case .detail(let id):
                        FeedbackDetailView(feedbackId: id)
                    case .insights:
                        FeedbackInsightsView()
                    }
                }
        }
    }
}

enum FeedbackRoute: Hashable {
    case detail(id: String)
    case insights
}
