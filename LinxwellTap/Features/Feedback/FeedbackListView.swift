import SwiftUI

/// Feedback list with status filter — matches feedback/index.tsx
struct FeedbackListView: View {
    @Environment(APIClient.self) private var api
    @State private var feedbackItems: [FeedbackItem] = []
    @State private var selectedStatus: FeedbackStatus = .all
    @State private var isLoading = true
    @State private var currentPage = 1
    @State private var total = 0

    private let pageSize = 20

    var body: some View {
        VStack(spacing: 0) {
            // Status filter chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(FeedbackStatus.allCases) { status in
                        FilterChip(
                            title: status.displayName,
                            isSelected: selectedStatus == status
                        ) {
                            selectedStatus = status
                            currentPage = 1
                            Task { await loadFeedback() }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }

            // List
            if feedbackItems.isEmpty && !isLoading {
                ContentUnavailableView(
                    "No Feedback",
                    systemImage: "bubble.left.and.text.bubble.right",
                    description: Text("Feedback will appear here when customers submit it")
                )
            } else {
                List(feedbackItems) { item in
                    NavigationLink(value: FeedbackRoute.detail(id: item.id)) {
                        FeedbackRow(item: item)
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Feedback")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: FeedbackRoute.insights) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(Theme.brandBlue)
                }
            }
        }
        .overlay {
            if isLoading && feedbackItems.isEmpty {
                ProgressView()
            }
        }
        .refreshable { await loadFeedback() }
        .task { await loadFeedback() }
    }

    private func loadFeedback() async {
        isLoading = true
        defer { isLoading = false }

        let offset = (currentPage - 1) * pageSize
        var path = "\(APIRoutes.Feedback.list)?limit=\(pageSize)&offset=\(offset)"
        if selectedStatus != .all {
            path += "&status=\(selectedStatus.rawValue)"
        }

        do {
            let response: FeedbackListResponse = try await api.get(path)
            feedbackItems = response.feedback
            total = response.total
        } catch {
            print("Failed to load feedback: \(error)")
        }
    }
}

// MARK: - Filter chip

private struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.appSmall)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(isSelected ? Theme.brandBlue : Theme.backgroundSecondary)
                .foregroundStyle(isSelected ? .white : Theme.textPrimary)
                .clipShape(Capsule())
        }
    }
}

// MARK: - Row

struct FeedbackRow: View {
    let item: FeedbackItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                // Star rating
                if let rating = item.rating {
                    HStack(spacing: 2) {
                        ForEach(1...5, id: \.self) { star in
                            Image(systemName: star <= rating ? "star.fill" : "star")
                                .font(.system(size: 10))
                                .foregroundStyle(star <= rating ? .yellow : Theme.textSecondary)
                        }
                    }
                }
                Spacer()
                StatusBadge(status: item.status)
            }

            Text(item.message ?? "No message")
                .font(.appBody)
                .lineLimit(2)
                .foregroundStyle(Theme.textPrimary)

            if let date = item.createdAt {
                Text(date)
                    .font(.appSmall)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct StatusBadge: View {
    let status: String

    var body: some View {
        Text(status.capitalized)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(backgroundColor.opacity(0.15))
            .foregroundStyle(backgroundColor)
            .clipShape(Capsule())
    }

    private var backgroundColor: Color {
        switch status {
        case "new": .blue
        case "read": .orange
        case "resolved": .green
        case "archived": .gray
        default: .secondary
        }
    }
}

// MARK: - Types

enum FeedbackStatus: String, CaseIterable, Identifiable {
    case all
    case new
    case read
    case resolved
    case archived

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .all: "All"
        case .new: "New"
        case .read: "Read"
        case .resolved: "Resolved"
        case .archived: "Archived"
        }
    }
}

struct FeedbackListResponse: Decodable {
    let feedback: [FeedbackItem]
    let total: Int
}

struct FeedbackItem: Decodable, Identifiable {
    let id: String
    let message: String?
    let status: String
    let rating: Int?
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, message, status, rating
        case createdAt = "created_at"
    }
}
