import SwiftUI

/// AI-powered feedback insights chat — matches feedback/insights.tsx
struct FeedbackInsightsView: View {
    @Environment(APIClient.self) private var api
    @State private var messages: [ChatMessage] = []
    @State private var inputText = ""
    @State private var isLoading = false
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            // Chat messages
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        // Welcome message
                        if messages.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: "sparkles")
                                    .font(.title2)
                                    .foregroundStyle(Theme.brandBlue)
                                Text("Feedback Insights")
                                    .font(.appHeadline)
                                Text("Ask me anything about your customer feedback. I can identify trends, summarise sentiment, and highlight areas for improvement.")
                                    .font(.appBody)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            .padding(20)
                            .background(Theme.backgroundSecondary)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        }

                        ForEach(messages) { message in
                            ChatBubble(message: message)
                                .id(message.id)
                        }
                    }
                    .padding(16)
                }
                .onChange(of: messages.count) { _, _ in
                    if let last = messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }

            Divider()

            // Input bar
            HStack(spacing: 12) {
                TextField("Ask about your feedback...", text: $inputText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...4)
                    .font(.appBody)
                    .focused($isInputFocused)

                Button {
                    Task { await sendMessage() }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                        .foregroundStyle(inputText.trimmingCharacters(in: .whitespaces).isEmpty ? .secondary : Theme.brandBlue)
                }
                .disabled(inputText.trimmingCharacters(in: .whitespaces).isEmpty || isLoading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .navigationTitle("Insights")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func sendMessage() async {
        let prompt = inputText.trimmingCharacters(in: .whitespaces)
        guard !prompt.isEmpty else { return }

        inputText = ""
        messages.append(ChatMessage(role: .user, content: prompt))
        isLoading = true
        defer { isLoading = false }

        do {
            let response: InsightsResponse = try await api.post(
                APIRoutes.Feedback.insights,
                body: InsightsRequest(prompt: prompt)
            )
            messages.append(ChatMessage(role: .assistant, content: response.response))
        } catch {
            messages.append(ChatMessage(role: .assistant, content: "Sorry, I couldn't process that request. Please try again."))
        }
    }
}

// MARK: - Types

private struct ChatMessage: Identifiable {
    let id = UUID()
    let role: Role
    let content: String

    enum Role { case user, assistant }
}

private struct ChatBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 60) }

            VStack(alignment: message.role == .user ? .trailing : .leading) {
                Text(message.content)
                    .font(.appBody)
                    .foregroundStyle(message.role == .user ? .white : Theme.textPrimary)
            }
            .padding(14)
            .background(message.role == .user ? Theme.brandBlue : Theme.backgroundSecondary)
            .clipShape(RoundedRectangle(cornerRadius: 16))

            if message.role == .assistant { Spacer(minLength: 60) }
        }
    }
}

private struct InsightsRequest: Encodable {
    let prompt: String
}

private struct InsightsResponse: Decodable {
    let response: String
}
