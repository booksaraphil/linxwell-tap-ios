import SwiftUI

/// Feedback tab navigation — list → detail, insights.
struct FeedbackNavigationStack: View {
    var body: some View {
        NavigationStack {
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
