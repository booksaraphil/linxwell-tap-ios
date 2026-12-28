import SwiftUI

// MARK: - Models (ports @linxwell/shared/tap/feedback-types + use-feedback.ts)

struct FeedbackItem: Decodable, Identifiable, Hashable {
    let id: String
    let status: String?
    let sentiment: String?
    let comment: String?
    let contactName: String?
    let contactEmail: String?
    let contactPhone: String?
    let isAnonymous: Bool?
    let wantsContact: Bool?
    let photoUrl: String?
    let createdAt: String?
}

struct FeedbackListResponse: Decodable {
    let feedback: [FeedbackItem]
    let total: Int?
}

enum FeedbackStatusFilter: String, CaseIterable {
    case new, archived

    var label: String {
        self == .new ? t("tapMobile.feedback.filterNew") : t("tapMobile.feedback.filterArchived")
    }
}

private struct FeedbackStatusBody: Encodable { let status: String }
private struct InsightsPromptBody: Encodable { let prompt: String }
private struct InsightsReply: Decodable { let response: String }

// MARK: - List (feedback/index.tsx)

struct FeedbackListView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router

    @State private var items: [FeedbackItem] = []
    @State private var total = 0
    @State private var status: FeedbackStatusFilter = .new
    @State private var searchText = ""
    @State private var isLoading = false
    @State private var error: String?
    @State private var hasLoaded = false
    @State private var showHowItWorks = false
    @State private var contactEnabled = false

    private var filtered: [FeedbackItem] {
        let query = searchText.trimmed.lowercased()
        guard !query.isEmpty else { return items }
        return items.filter {
            ($0.comment ?? "").lowercased().contains(query)
                || ($0.contactName ?? "").lowercased().contains(query)
                || ($0.contactEmail ?? "").lowercased().contains(query)
        }
    }

    /// Groups by calendar day, preserving the API ordering (newest first).
    private var sections: [(title: String, items: [FeedbackItem])] {
        var order: [String] = []
        var groups: [String: [FeedbackItem]] = [:]
        for item in filtered {
            let date = Formatting.date(from: item.createdAt) ?? .distantPast
            let key = date.formatted(.dateTime.year().month(.abbreviated).day()).uppercased()
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(item)
        }
        return order.map { ($0, groups[$0] ?? []) }
    }

    var body: some View {
        List {
            Section {
                PersonaliseSection(contactEnabled: $contactEnabled)
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t("tapMobile.feedback.personaliseTitle")).font(.subheadline.bold()).foregroundStyle(.primary)
                    Text(t("tapMobile.feedback.personaliseSubtitle")).font(.caption)
                }
                .textCase(nil)
            }

            Section {
                Picker(t("tapMobile.feedback.headerTitle"), selection: $status) {
                    ForEach(FeedbackStatusFilter.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                Text(t("tapMobile.feedback.itemCount", ["count": total]))
                    .font(.caption.bold())
                    .foregroundStyle(Theme.brandBlue)
                    .textCase(.uppercase)
            }

            if hasLoaded && filtered.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label(
                            searchText.nilIfBlank != nil ? t("tapMobile.feedback.emptyNoResults") : t("tapMobile.feedback.emptyNoFeedback"),
                            systemImage: "bubble.left.and.text.bubble.right"
                        )
                    } description: {
                        Text(searchText.nilIfBlank != nil ? t("tapMobile.feedback.emptyNoResultsBody") : t("tapMobile.feedback.emptyNoFeedbackBody"))
                    }
                    .listRowBackground(Color.clear)
                }
            }

            ForEach(sections, id: \.title) { section in
                Section(section.title) {
                    ForEach(section.items) { item in
                        NavigationLink(value: FeedbackRoute.detail(id: item.id)) {
                            FeedbackRow(item: item)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(t("tapMobile.feedback.headerTitle"))
        .businessSwitcher()
        .searchable(text: $searchText, prompt: t("tapMobile.feedback.searchPlaceholder"))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showHowItWorks = true } label: {
                    Image(systemName: "lightbulb")
                }
                .accessibilityLabel(t("tapMobile.feedback.howItWorksAccessibility"))
                NavigationLink(value: FeedbackRoute.insights) {
                    Image(systemName: "sparkles")
                }
                .accessibilityLabel(t("tapMobile.feedback.insightsAccessibility"))
            }
        }
        .sheet(isPresented: $showHowItWorks) { FeedbackHowItWorksSheet() }
        .refreshable { await load() }
        .loadState(isLoading: isLoading, hasContent: hasLoaded, error: error) { await load() }
        .task(id: "\(status.rawValue)-\(session.tenantId ?? "")") { await load() }
        .onChange(of: router.feedbackPath) { old, new in
            // Returning from detail (status may have changed) → refresh.
            if new.count < old.count { Task { await load() } }
        }
    }

    private func load() async {
        guard session.hasTenant else {
            items = []
            total = 0
            hasLoaded = true
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let path = queryPath("/api/feedback", [("status", status.rawValue), ("limit", "50"), ("offset", "0")])
            let response: FeedbackListResponse = try await api.get(path)
            items = response.feedback
            total = response.total ?? response.feedback.count
            error = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Row — ports `FeedbackCard`.
private struct FeedbackRow: View {
    let item: FeedbackItem

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let photo = item.photoUrl {
                RemoteImage(url: photo)
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    if item.status == "new" {
                        Circle().fill(Theme.brandBlue).frame(width: 8, height: 8)
                            .accessibilityLabel("Unread")
                    }
                    SentimentBadge(sentiment: item.sentiment ?? "")
                    if item.wantsContact == true {
                        Text("Wants contact").font(.caption2.weight(.medium)).foregroundStyle(.orange)
                    }
                    Spacer(minLength: 4)
                    Text(Formatting.relative(item.createdAt))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if let comment = item.comment?.nilIfBlank {
                    Text(comment).lineLimit(2)
                } else {
                    Text("No comment").italic().foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// "Personalise your feedback" setup cards.
private struct PersonaliseSection: View {
    @Binding var contactEnabled: Bool
    @Environment(AppRouter.self) private var router

    var body: some View {
        setupRow("paintpalette", .orange,
                 title: t("tapMobile.feedback.setupCustomiseLandingTitle"),
                 desc: t("tapMobile.feedback.setupCustomiseLandingDesc"),
                 action: (t("tapMobile.feedback.setupCustomiseLandingAction"), { router.openProfile(.design) }))
        setupRow("star", Theme.brandBlue,
                 title: t("tapMobile.feedback.setupBoostReviewsTitle"),
                 desc: t("tapMobile.feedback.setupBoostReviewsDesc"),
                 action: (t("tapMobile.feedback.setupBoostReviewsAction"), { router.openProfile(.reviews) }))
        setupRow("eye", .green,
                 title: t("tapMobile.feedback.setupPreviewTitle"),
                 desc: t("tapMobile.feedback.setupPreviewDesc"),
                 action: nil)

        HStack(alignment: .top, spacing: 12) {
            IconTile(systemImage: "exclamationmark.triangle", color: .orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(t("tapMobile.feedback.setupResolveTitle")).font(.subheadline.weight(.medium))
                Text(t("tapMobile.feedback.setupResolveDesc")).font(.caption).foregroundStyle(.secondary)
                Toggle(isOn: $contactEnabled) {
                    Text(contactEnabled ? t("tapMobile.feedback.setupResolveEnabled") : t("tapMobile.feedback.setupResolveDisabled"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .tint(Theme.brandBlue)
            }
        }

        HStack(spacing: 12) {
            IconTile(systemImage: "gift", color: .pink)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(t("tapMobile.feedback.setupRewardsTitle")).font(.subheadline.weight(.medium))
                    Text(t("tapMobile.feedback.setupRewardsBeta"))
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 4))
                }
                Text(t("tapMobile.feedback.setupRewardsDesc")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: .constant(false)).labelsHidden().disabled(true)
        }
    }

    private func setupRow(_ icon: String, _ color: Color, title: String, desc: String, action: (String, () -> Void)?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            IconTile(systemImage: icon, color: color)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.medium))
                Text(desc).font(.caption).foregroundStyle(.secondary)
                if let action {
                    Button(action.0, action: action.1)
                        .font(.caption.weight(.medium))
                        .buttonStyle(.borderless)
                }
            }
        }
    }
}

private struct FeedbackHowItWorksSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let steps: [(String, Color, Int)] = [
        ("bubble.left", .blue, 1), ("star", .orange, 2), ("sparkles", .purple, 3),
        ("person.2", .green, 4), ("lock", .gray, 5),
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(t("tapMobile.feedback.howItWorksModalSubtitle"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
                ForEach(steps, id: \.2) { icon, color, index in
                    HStack(alignment: .top, spacing: 12) {
                        IconTile(systemImage: icon, color: color, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t("tapMobile.feedback.howItWorksStep\(index)Title")).font(.subheadline.bold())
                            Text(t("tapMobile.feedback.howItWorksStep\(index)Desc")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .navigationTitle(t("tapMobile.feedback.howItWorksModalTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(t("mobile.common.done")) { dismiss() } }
            }
        }
        .presentationDetents([.large, .medium])
    }
}

// MARK: - Detail (feedback/[id].tsx)

struct FeedbackDetailView: View {
    let feedbackId: String

    @Environment(APIClient.self) private var api
    @Environment(\.dismiss) private var dismiss
    @State private var item: FeedbackItem?
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var isUpdating = false
    @State private var showPhoto = false
    @State private var updatedStatus: String?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let item {
                content(item)
            } else if isLoading {
                ProgressView().controlSize(.large)
            } else if let loadError {
                ErrorStateView(message: loadError) { await load() }
            } else {
                ContentUnavailableView(t("tapMobile.feedbackDetail.notFoundText"), systemImage: "questionmark.bubble")
            }
        }
        .navigationTitle(t("tapMobile.feedbackDetail.headerTitle"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .alert(t("tapMobile.feedbackDetail.updatedTitle"), isPresented: Binding(
            get: { updatedStatus != nil }, set: { if !$0 { updatedStatus = nil } }
        )) {
            Button(t("mobile.common.done")) { dismiss() }
        } message: {
            Text(t("tapMobile.feedbackDetail.updatedBody", ["status": updatedStatus ?? ""]))
        }
        .errorAlert($errorMessage)
        .fullScreenCover(isPresented: $showPhoto) {
            PhotoLightbox(url: item?.photoUrl)
        }
    }

    private func content(_ item: FeedbackItem) -> some View {
        let isAnonymous = item.isAnonymous ?? false
        let displayName = item.contactName?.nilIfBlank
            ?? (isAnonymous ? t("tapMobile.feedbackDetail.anonymousName") : t("tapMobile.feedbackDetail.customerName"))

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Capsule().fill(sentimentColor(item.sentiment)).frame(height: 4)

                HStack(spacing: 8) {
                    SentimentBadge(sentiment: item.sentiment ?? "")
                    if item.wantsContact == true {
                        Text(t("tapMobile.feedbackDetail.wantsContactBadge"))
                            .font(.caption2.bold())
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .foregroundStyle(.orange)
                            .background(Color.orange.opacity(0.15), in: Capsule())
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(displayName).font(.title3.bold())
                    Text(Formatting.relative(item.createdAt)).font(.subheadline).foregroundStyle(.secondary)
                }

                if let photo = item.photoUrl {
                    Button { showPhoto = true } label: {
                        RemoteImage(url: photo)
                            .frame(height: 220)
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .accessibilityLabel(t("tapMobile.feedbackDetail.viewPhotoA11y"))
                }

                Group {
                    if let comment = item.comment?.nilIfBlank {
                        Text(comment)
                    } else {
                        Text(t("tapMobile.feedbackDetail.noComment")).italic().foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 12))

                if !isAnonymous {
                    contactCard(item)
                } else {
                    Text(t("tapMobile.feedbackDetail.anonymousText")).font(.caption).foregroundStyle(.secondary)
                }

                actionButtons(item)

                NavigationLink(value: FeedbackRoute.insights) {
                    Text(t("tapMobile.feedbackDetail.insightsButton"))
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(uiColor: .separator)))
                }
            }
            .padding(16)
        }
        .background(Theme.backgroundPrimary)
    }

    private func contactCard(_ item: FeedbackItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionCaption(text: t("tapMobile.feedbackDetail.contactSection"))
            if let name = item.contactName?.nilIfBlank {
                LabeledContent(t("tapMobile.feedbackDetail.nameLabel"), value: name)
            }
            if let email = item.contactEmail?.nilIfBlank, let url = URL(string: "mailto:\(email)") {
                LabeledContent(t("tapMobile.feedbackDetail.emailLabel")) {
                    Link(email, destination: url)
                }
                .accessibilityLabel(t("tapMobile.feedbackDetail.emailA11y", ["email": email]))
            }
            if let phone = item.contactPhone?.nilIfBlank,
               let url = URL(string: "tel:\(phone.filter { !$0.isWhitespace })") {
                LabeledContent(t("tapMobile.feedbackDetail.phoneLabel")) {
                    Link(phone, destination: url)
                }
                .accessibilityLabel(t("tapMobile.feedbackDetail.phoneA11y", ["phone": phone]))
            }
            if item.wantsContact != true {
                Text(t("tapMobile.feedbackDetail.noReplyAsked", default: "They didn\u{2019}t ask for a reply."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .padding(16)
        .background(Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private func actionButtons(_ item: FeedbackItem) -> some View {
        HStack(spacing: 12) {
            switch item.status {
            case "new":
                statusButton(t("tapMobile.feedbackDetail.resolveButton"), color: .green, status: "resolved")
                statusButton(t("tapMobile.feedbackDetail.archiveButton"), color: .gray, status: "archived")
            case "resolved":
                statusButton(t("tapMobile.feedbackDetail.archiveButton"), color: .gray, status: "archived")
            case "archived":
                statusButton(t("tapMobile.feedbackDetail.reopenButton"), color: Theme.brandBlue, status: "new")
            default:
                EmptyView()
            }
        }
        .disabled(isUpdating)
    }

    private func statusButton(_ title: String, color: Color, status: String) -> some View {
        Button {
            Task { await updateStatus(status) }
        } label: {
            Text(title)
                .font(.subheadline.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .foregroundStyle(color)
                .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                .opacity(isUpdating ? 0.5 : 1)
        }
        .buttonStyle(.plain)
    }

    private func sentimentColor(_ sentiment: String?) -> Color {
        switch sentiment {
        case "great": Color(hex: 0x22C55E)
        case "good": Color(hex: 0x3B82F6)
        case "not_great": Color(hex: 0xEF4444)
        default: Color(hex: 0xF59E0B)
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            item = try await api.get("/api/feedback/\(feedbackId)")
            loadError = nil
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func updateStatus(_ status: String) async {
        isUpdating = true
        defer { isUpdating = false }
        do {
            try await api.send("/api/feedback/\(feedbackId)", method: .put, body: FeedbackStatusBody(status: status))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            updatedStatus = status
        } catch {
            errorMessage = t("tapMobile.feedbackDetail.errorUpdateBody")
        }
    }
}

/// Full-screen photo viewer with pinch-to-zoom.
struct PhotoLightbox: View {
    let url: String?
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            RemoteImage(url: url, contentMode: .fit)
                .scaleEffect(scale)
                .gesture(MagnifyGesture().onChanged { scale = max(1, $0.magnification) }.onEnded { _ in
                    withAnimation { scale = 1 }
                })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onTapGesture { dismiss() }
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(.black.opacity(0.5), in: Circle())
            }
            .padding()
            .accessibilityLabel(t("tapMobile.feedbackDetail.closePhotoA11y"))
        }
    }
}

// MARK: - Insights chat (feedback/insights.tsx)

struct FeedbackInsightsView: View {
    @Environment(APIClient.self) private var api

    private struct Message: Identifiable {
        let id = UUID()
        let isUser: Bool
        let content: String
    }

    @State private var messages: [Message] = []
    @State private var input = ""
    @State private var isSending = false
    @FocusState private var inputFocused: Bool

    private var prompts: [String] {
        (1...4).map { t("tapMobile.feedbackInsights.prompt\($0)") }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    Text(t("tapMobile.feedbackInsights.headerSubtitle"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if messages.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(t("tapMobile.feedbackInsights.alfieName"), systemImage: "sparkles")
                                .font(.subheadline.bold())
                                .foregroundStyle(Theme.brandBlue)
                            Text(t("tapMobile.feedbackInsights.alfieIntro"))
                                .foregroundStyle(.secondary)
                        }
                        .padding(16)
                        .background(Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 16))

                        FlowLayout(spacing: 8) {
                            ForEach(prompts, id: \.self) { prompt in
                                Button(prompt) { Task { await send(prompt) } }
                                    .font(.caption.weight(.medium))
                                    .buttonStyle(.bordered)
                                    .buttonBorderShape(.capsule)
                                    .tint(.secondary)
                            }
                        }
                    }

                    ForEach(messages) { message in
                        HStack {
                            if message.isUser { Spacer(minLength: 48) }
                            Text(LocalizedStringKey(message.content))
                                .textSelection(.enabled)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .foregroundStyle(message.isUser ? .white : .primary)
                                .background(message.isUser ? Theme.brandBlue : Theme.backgroundSecondary,
                                            in: RoundedRectangle(cornerRadius: 18))
                            if !message.isUser { Spacer(minLength: 48) }
                        }
                        .id(message.id)
                    }

                    if isSending {
                        ProgressView()
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .background(Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 18))
                            .id("typing")
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.backgroundPrimary)
            .onChange(of: messages.count) { _, _ in
                withAnimation { proxy.scrollTo(messages.last?.id, anchor: .bottom) }
            }
            .onChange(of: isSending) { _, sending in
                if sending { withAnimation { proxy.scrollTo("typing", anchor: .bottom) } }
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 8) {
                TextField(t("tapMobile.feedbackInsights.inputPlaceholder"), text: $input, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($inputFocused)
                    .submitLabel(.send)
                    .onSubmit { Task { await send(nil) } }
                    .disabled(isSending)
                Button {
                    Task { await send(nil) }
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.title)
                }
                .disabled(input.nilIfBlank == nil || isSending)
                .accessibilityLabel(t("tapMobile.feedbackInsights.sendA11y"))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)
        }
        .navigationTitle(t("tapMobile.feedbackInsights.headerTitle"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func send(_ text: String?) async {
        guard let prompt = (text ?? input).nilIfBlank, !isSending else { return }
        input = ""
        messages.append(Message(isUser: true, content: prompt))
        isSending = true
        defer { isSending = false }
        do {
            let reply: InsightsReply = try await api.post(APIRoutes.Feedback.insights, body: LocationScoped(
                locationId: try await api.currentLocationId(), body: InsightsPromptBody(prompt: prompt)
            ))
            messages.append(Message(isUser: false, content: reply.response))
        } catch {
            messages.append(Message(isUser: false, content: t("tapMobile.feedbackInsights.errorResponse")))
        }
    }
}

// MARK: - Flow layout (wrapping chips)

/// Simple wrapping layout for chip rows (RN `flex-wrap`).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        for row in rows {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row { var indices: [Int] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        var y: CGFloat = 0
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].indices.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                y += rows[rows.count - 1].height + spacing
                rows.append(Row(y: y))
            }
            var row = rows[rows.count - 1]
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}
