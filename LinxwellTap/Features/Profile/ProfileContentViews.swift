import SwiftUI

// Review inbox and the full actions editor. The editor saves by sending the complete
// `actions` array (unchanged actions are re-sent as-is).

// MARK: - Reviews models (use-reviews.ts)

struct ReviewItem: Decodable, Identifiable, Hashable {
    var id: String
    var customerName: String?
    var rating: Int?
    var comment: String?
    var sentiment: String?
    var contactEmail: String?
    var contactPhone: String?
    var photoUrl: String?
    var createdAt: String?
}

struct ReviewsResponse: Decodable {
    var reviews: [ReviewItem]
    var total: Int?
}

extension APIClient {
    func reviews(filter: String, limit: Int) async throws -> ReviewsResponse {
        try await get(queryPath("/api/reviews", [("filter", filter), ("page", "1"), ("limit", String(limit))]))
    }
}

// MARK: - Review inbox + detail (reviews/inbox.tsx, reviews/[id].tsx)

struct ReviewInboxView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session

    @Environment(LocationStore.self) private var locations
    @State private var filter = "all"
    @State private var reviews: [ReviewItem] = []
    @State private var total = 0
    @State private var hasLoaded = false
    @State private var isLoading = false
    @State private var loadError: String?

    var body: some View {
        List {
            Section {
                Picker("", selection: $filter) {
                    Text(t("tapMobile.reviewsInbox.filterAll")).tag("all")
                    Text(t("tapMobile.reviewsInbox.filterPositive")).tag("positive")
                    Text(t("tapMobile.reviewsInbox.filterNegative")).tag("negative")
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                // The server can't filter reviews by location yet.
                Text([t("tapMobile.reviewsInbox.reviewCount", ["count": total]),
                      locations.locations.count > 1 ? t("tapMobile.team.locationLabel_all") : nil]
                    .compactMap(\.self).joined(separator: " · "))
            }
            ForEach(reviews) { review in
                NavigationLink(value: ProfileRoute.reviewDetail(review)) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(review.customerName ?? "").font(.subheadline.weight(.medium))
                            Spacer()
                            Text(Formatting.relative(review.createdAt)).font(.caption2).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 8) {
                            StarRatingView(rating: review.rating ?? 0)
                            SentimentBadge(sentiment: review.sentiment ?? "")
                        }
                        if let comment = review.comment?.nilIfBlank {
                            Text(comment).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    .padding(.vertical, 2)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .navigationTitle(t("tapMobile.reviewsInbox.headerTitle"))
        .overlay {
            if hasLoaded && reviews.isEmpty {
                ContentUnavailableView {
                    Label(t("tapMobile.reviewsInbox.emptyTitle"), systemImage: "star")
                } description: { Text(t("tapMobile.reviewsInbox.emptyBody")) }
            }
        }
        .loadState(isLoading: isLoading, hasContent: hasLoaded, error: loadError) { await load() }
        .refreshable { await load() }
        .task(id: "\(filter)|\(session.tenantId ?? "")") { await load() }
    }

    private func load() async {
        guard session.hasTenant else { hasLoaded = true; return }
        isLoading = true
        defer { isLoading = false }
        do {
            let response = try await api.reviews(filter: filter, limit: 50)
            reviews = response.reviews
            total = response.total ?? response.reviews.count
            loadError = nil
            hasLoaded = true
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }
}

/// Receives the review from the inbox (RN refetches 100 reviews to find it by id).
struct ReviewDetailView: View {
    let review: ReviewItem

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(review.customerName ?? "").font(.title3.bold())
                    Text(Formatting.relative(review.createdAt)).font(.subheadline).foregroundStyle(.secondary)
                    StarRatingView(rating: review.rating ?? 0, size: 18)
                    SentimentBadge(sentiment: review.sentiment ?? "")
                }
                .padding(.vertical, 4)
            }
            if let photo = review.photoUrl {
                Section {
                    RemoteImage(url: photo).frame(height: 220).listRowInsets(EdgeInsets())
                }
            }
            Section {
                if let comment = review.comment?.nilIfBlank {
                    Text(comment).textSelection(.enabled)
                } else {
                    Text(t("tapMobile.reviewDetail.noComment", default: "No comment left")).italic().foregroundStyle(.secondary)
                }
            }
            if review.contactEmail != nil || review.contactPhone != nil {
                Section(t("tapMobile.reviewDetail.contactSection", default: "Contact")) {
                    if let email = review.contactEmail, let url = URL(string: "mailto:\(email)") {
                        Link(destination: url) { Label(email, systemImage: "envelope") }
                    }
                    if let phone = review.contactPhone, let url = URL(string: "tel:\(phone.filter { !$0.isWhitespace })") {
                        Link(destination: url) { Label(phone, systemImage: "phone") }
                    }
                }
            }
        }
        .navigationTitle(t("tapMobile.reviewDetail.headerTitle", default: "Review"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Actions editor ((profile-stack)/experiences/index.tsx)

struct ExperiencesListView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(PageConfigStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private struct EditableAction: Identifiable, Equatable {
        let id = UUID()
        var source: PageConfigAction
    }

    private static let actionTypes: [(type: String, label: String, icon: String, desc: String)] = [
        ("review", "Review", "⭐", "Collect Google reviews"), ("feedback", "Feedback", "💬", "Private customer feedback"),
        ("loyalty", "Loyalty", "🎁", "Loyalty stamp card"), ("custom_link", "Custom Link", "🔗", "Open any URL"),
        ("website", "Website", "🌐", "Your website"), ("wifi", "WiFi", "📶", "Share WiFi credentials"),
        ("instagram", "Instagram", "📷", "Follow on Instagram"), ("facebook", "Facebook", "👤", "Follow on Facebook"),
        ("tiktok", "TikTok", "🎵", "Follow on TikTok"), ("youtube", "YouTube", "▶️", "Subscribe on YouTube"),
        ("book", "Book", "📅", "Book an appointment"), ("services", "Services", "📋", "View service menu"),
        ("pay_by_bank", "Pay by Bank", "💳", "Bank payment link"), ("entertainment", "Entertainment", "🎮", "Fun content"),
    ]
    private static let urlTypes: Set<String> = ["custom_link", "website", "instagram", "facebook", "tiktok", "youtube"]

    @State private var actions: [EditableAction] = []
    @State private var baseline: [EditableAction] = []
    @State private var editingURL: EditableAction?
    @State private var urlDraft = ""
    @State private var showPicker = false
    @State private var confirmDiscard = false
    @State private var isSaving = false
    @State private var notice: String?
    @State private var errorMessage: String?

    private var hasChanges: Bool { actions.map(\.source) != baseline.map(\.source) }

    var body: some View {
        List {
            Section {
                if actions.isEmpty && store.response != nil {
                    Text(t("tapMobile.experienceEditor.noActionsText")).foregroundStyle(.secondary)
                }
                ForEach($actions) { $item in
                    HStack {
                        Text(Self.actionTypes.first { $0.type == item.source.actionType }?.icon ?? "🔗")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.source.label).font(.subheadline.weight(.medium))
                            if let url = item.source.url?.nilIfBlank {
                                Text(url).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer()
                        Toggle("", isOn: $item.source.isEnabled).labelsHidden()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard Self.urlTypes.contains(item.source.actionType) else { return }
                        urlDraft = item.source.url ?? ""
                        editingURL = item
                    }
                }
                .onMove { actions.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { actions.remove(atOffsets: $0) }

                Button { showPicker = true } label: { Label(t("tapMobile.experienceEditor.addAction", default: "Add action"), systemImage: "plus") }
            } header: {
                Text(t("tapMobile.experienceEditor.actionsSection", ["count": actions.count]))
            } footer: {
                Text(t("tapMobile.experiences.howItWorksStep3Title"))
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle(t("tapMobile.experienceEditor.actionsSection", ["count": actions.count]))
        .tracksUnsavedEdits(hasChanges)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(hasChanges)
        .toolbar {
            if hasChanges {
                ToolbarItem(placement: .cancellationAction) {
                    Button(t("mobile.common.cancel")) { confirmDiscard = true }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(isSaving ? t("tapMobile.experienceEditor.savingButton") : t("tapMobile.experienceEditor.saveButton")) {
                    Task { await save() }
                }
                .disabled(!hasChanges || isSaving)
            }
        }
        .overlay { if store.response == nil { ProgressView().controlSize(.large) } }
        .onChange(of: store.response == nil, initial: true) { _, _ in syncFromStore() }
        .confirmationDialog(t("tapMobile.experienceEditor.unsavedTitle"), isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button(t("tapMobile.experienceEditor.discard"), role: .destructive) { dismiss() }
            Button(t("tapMobile.experienceEditor.keepEditing"), role: .cancel) {}
        } message: { Text(t("tapMobile.experienceEditor.unsavedBody")) }
        .alert(t("tapMobile.experienceEditor.editUrlTitle"), isPresented: Binding(get: { editingURL != nil }, set: { if !$0 { editingURL = nil } })) {
            TextField("https://", text: $urlDraft).keyboardType(.URL).textInputAutocapitalization(.never)
            Button(t("mobile.common.cancel"), role: .cancel) {}
            Button(t("tapMobile.experienceEditor.editUrlSave")) {
                if let target = editingURL, let index = actions.firstIndex(where: { $0.id == target.id }) {
                    actions[index].source.url = urlDraft.nilIfBlank
                }
            }
        } message: {
            Text(t("tapMobile.experienceEditor.editUrlBody", ["label": editingURL?.source.label ?? ""]))
        }
        .sheet(isPresented: $showPicker) {
            NavigationStack {
                List(Self.actionTypes, id: \.type) { type in
                    Button {
                        actions.append(EditableAction(source: PageConfigAction(
                            id: "", actionType: type.type, label: type.label, url: nil,
                            sortOrder: actions.count, isEnabled: true, icon: nil, metadata: nil
                        )))
                        showPicker = false
                    } label: {
                        HStack(spacing: 12) {
                            Text(type.icon).font(.title2)
                            VStack(alignment: .leading) {
                                Text(type.label).foregroundStyle(.primary)
                                Text(type.desc).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .navigationTitle(t("tapMobile.experienceEditor.addAction", default: "Add action"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("mobile.common.cancel")) { showPicker = false } } }
            }
            .presentationDetents([.medium, .large])
        }
        .alert(t("tapMobile.experienceEditor.savedTitle"), isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(t("mobile.common.done"), role: .cancel) {}
        } message: { Text(notice ?? "") }
        .errorAlert($errorMessage)
    }

    private func syncFromStore() {
        actions = store.actions.sorted { $0.sortOrder < $1.sortOrder }.map { EditableAction(source: $0) }
        baseline = actions
    }

    private func save() async {
        let payload = actions.enumerated().map { index, item in
            PageConfigActionUpdate(id: item.source.id, actionType: item.source.actionType, label: item.source.label,
                                   url: item.source.url, sortOrder: index, isEnabled: item.source.isEnabled, icon: item.source.icon, metadata: item.source.metadata)
        }
        isSaving = true
        defer { isSaving = false }
        do {
            try await store.update(PageConfigUpdate(actions: payload), api: api, session: session)
            syncFromStore()
            notice = t("tapMobile.experienceEditor.savedBody")
        } catch {
            errorMessage = t("tapMobile.experienceEditor.errorSaveBody")
        }
    }
}
