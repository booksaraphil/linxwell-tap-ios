import SwiftUI

/// Feedback detail with status update — matches feedback/[id].tsx
struct FeedbackDetailView: View {
    let feedbackId: String
    @Environment(APIClient.self) private var api
    @State private var item: FeedbackItem?
    @State private var isUpdating = false

    var body: some View {
        Group {
            if let item {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        // Rating
                        if let rating = item.rating {
                            HStack(spacing: 4) {
                                ForEach(1...5, id: \.self) { star in
                                    Image(systemName: star <= rating ? "star.fill" : "star")
                                        .font(.title3)
                                        .foregroundStyle(star <= rating ? .yellow : Theme.textSecondary)
                                }
                            }
                        }

                        // Message
                        Text(item.message ?? "No message provided")
                            .font(.appBody)
                            .foregroundStyle(Theme.textPrimary)

                        // Metadata
                        if let date = item.createdAt {
                            Label(date, systemImage: "clock")
                                .font(.appCaption)
                                .foregroundStyle(Theme.textSecondary)
                        }

                        Divider()

                        // Status actions
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Update Status")
                                .font(.appSubheadline)

                            HStack(spacing: 10) {
                                ForEach(["read", "resolved", "archived"], id: \.self) { status in
                                    Button(status.capitalized) {
                                        Task { await updateStatus(status) }
                                    }
                                    .font(.appSmall)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(item.status == status ? Theme.brandBlue : Theme.backgroundSecondary)
                                    .foregroundStyle(item.status == status ? .white : Theme.textPrimary)
                                    .clipShape(Capsule())
                                    .disabled(isUpdating)
                                }
                            }
                        }
                    }
                    .padding(24)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Feedback")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        do {
            item = try await api.get(APIRoutes.Feedback.detail(feedbackId))
        } catch {
            print("Failed to load feedback detail: \(error)")
        }
    }

    private func updateStatus(_ status: String) async {
        isUpdating = true
        defer { isUpdating = false }

        do {
            try await api.send(
                APIRoutes.Feedback.detail(feedbackId),
                method: .put,
                body: StatusUpdate(status: status)
            )
            // Refresh
            await load()
        } catch {
            print("Failed to update status: \(error)")
        }
    }
}

private struct StatusUpdate: Encodable {
    let status: String
}
