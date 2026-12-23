import SwiftUI

// Page-config–backed Profile screens: Wi-Fi, Google reviews + socials, review inbox,
// custom links and the full actions editor. All of them save by sending the complete
// `actions` array (unchanged actions are re-sent as-is).

// MARK: - Wi-Fi ((profile-stack)/wifi.tsx)

struct WifiSettingsView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(PageConfigStore.self) private var store

    private struct Form: Equatable {
        var ssid = ""
        var password = ""
        var security = "WPA2"
        var hidden = false
        var enabled = true
    }

    private static let securityOptions = [("WPA", "WPA"), ("WPA2", "WPA2"), ("WEP", "WEP"), ("nopass", "Open")]

    @State private var form = Form()
    @State private var baseline: Form?
    @State private var showPassword = false
    @State private var showHowItWorks = false
    @State private var isSaving = false
    @State private var notice: String?
    @State private var errorMessage: String?

    private var existing: PageConfigAction? { store.action(ofType: "wifi") }
    private var isDirty: Bool { baseline != nil && form != baseline }

    var body: some View {
        SwiftUI.Form {
            Section {
                Toggle(isOn: $form.enabled) {
                    VStack(alignment: .leading) {
                        Text(t("tapMobile.wifi.showOnPageTitle"))
                        Text(t("tapMobile.wifi.showOnPageSub")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section(t("tapMobile.wifi.ssidLabel")) {
                TextField(t("tapMobile.wifi.ssidPlaceholder"), text: $form.ssid)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section {
                HStack {
                    Group {
                        if showPassword {
                            TextField(existing != nil ? "••••••••" : t("tapMobile.wifi.passwordPlaceholder"), text: $form.password)
                        } else {
                            SecureField(existing != nil ? "••••••••" : t("tapMobile.wifi.passwordPlaceholder"), text: $form.password)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    Button(showPassword ? t("tapMobile.wifi.hidePassword") : t("tapMobile.wifi.showPassword")) { showPassword.toggle() }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .accessibilityLabel(showPassword ? t("tapMobile.wifi.hidePasswordA11y") : t("tapMobile.wifi.showPasswordA11y"))
                }
            } header: {
                Text(t("tapMobile.wifi.passwordLabel"))
            } footer: {
                // The server never returns the password; leaving it blank keeps the saved one.
                if existing != nil && form.password.isEmpty { Text(t("tapMobile.wifi.passwordKeepHint", default: "Leave blank to keep the current password.")) }
            }
            Section {
                Picker(t("tapMobile.wifi.securityLabel"), selection: $form.security) {
                    ForEach(Self.securityOptions, id: \.0) { Text($0.1).tag($0.0) }
                }
                Toggle(isOn: $form.hidden) {
                    VStack(alignment: .leading) {
                        Text(t("tapMobile.wifi.hiddenNetworkTitle"))
                        Text(t("tapMobile.wifi.hiddenNetworkSub")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(t("tapMobile.wifi.headerTitle"))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showHowItWorks = true } label: { Image(systemName: "lightbulb") }
                    .accessibilityLabel(t("tapMobile.wifi.howItWorksA11y"))
                if isDirty {
                    Button(isSaving ? t("tapMobile.wifi.savingText", default: t("mobile.common.saving")) : t("mobile.common.save")) { Task { await save() } }
                        .bold()
                        .disabled(isSaving)
                        .accessibilityLabel(isSaving ? t("tapMobile.wifi.savingA11y") : t("tapMobile.wifi.saveA11y"))
                }
            }
        }
        .sheet(isPresented: $showHowItWorks) {
            HowItWorksSheet(titleKey: "tapMobile.wifi.modalTitle", subtitleKey: "tapMobile.wifi.modalSubtitle",
                            stepPrefix: "tapMobile.wifi.step", icons: ["wifi", "wave.3.right", "gearshape", "list.bullet", "lifepreserver"])
        }
        .overlay { if store.response == nil { ProgressView().controlSize(.large) } }
        .onChange(of: store.response == nil, initial: true) { _, _ in syncFromStore() }
        .alert(t("tapMobile.wifi.savedTitle"), isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(t("mobile.common.done"), role: .cancel) {}
        } message: { Text(notice ?? "") }
        .errorAlert($errorMessage)
    }

    private func syncFromStore() {
        guard store.response != nil else { return }
        var loaded = Form()
        if let action = existing {
            loaded.enabled = action.isEnabled
            loaded.ssid = action.metadata?["ssid"]?.stringValue ?? ""
            loaded.security = action.metadata?["security"]?.stringValue ?? "WPA2"
            loaded.hidden = action.metadata?["hidden"]?.boolValue ?? false
        }
        form = loaded
        baseline = loaded
    }

    private func save() async {
        guard let ssid = form.ssid.nilIfBlank else {
            errorMessage = t("tapMobile.wifi.errorSsidRequired")
            return
        }
        var metadata: [String: JSONValue] = ["ssid": .string(ssid), "security": .string(form.security), "hidden": .bool(form.hidden)]
        if let password = form.password.nilIfBlank { metadata["password"] = .string(password) }

        var actions = store.actionUpdates(excluding: ["wifi"])
        // Keep Wi-Fi's existing position (RN moves it to the end on every save).
        actions.append(PageConfigActionUpdate(
            id: existing?.id, actionType: "wifi", label: "Wi-Fi", url: nil,
            sortOrder: existing?.sortOrder ?? actions.count, isEnabled: form.enabled, metadata: .object(metadata)
        ))
        isSaving = true
        defer { isSaving = false }
        do {
            try await store.update(PageConfigUpdate(actions: actions), api: api, session: session)
            syncFromStore()
            notice = t("tapMobile.wifi.savedBody")
        } catch {
            errorMessage = t("tapMobile.wifi.errorSaveBody")
        }
    }
}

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

private struct ReviewsResponse: Decodable {
    var reviews: [ReviewItem]
    var total: Int?
}

private extension APIClient {
    func reviews(filter: String, limit: Int) async throws -> ReviewsResponse {
        try await get(queryPath("/api/reviews", [("filter", filter), ("page", "1"), ("limit", String(limit))]))
    }
}

// MARK: - Google reviews + social links ((profile-stack)/reviews/index.tsx)

struct ReviewsListView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(PageConfigStore.self) private var store

    private struct Link: Equatable {
        var url = ""
        var enabled = false
        var actionId: String?
    }

    private static let platforms: [(type: String, label: String, placeholder: String)] = [
        ("instagram", "Instagram", "https://instagram.com/yourbusiness"),
        ("facebook", "Facebook", "https://facebook.com/yourbusiness"),
        ("tiktok", "TikTok", "https://tiktok.com/@yourbusiness"),
        ("youtube", "YouTube", "https://youtube.com/@yourbusiness"),
    ]

    @State private var review = Link()
    @State private var socials: [String: Link] = [:]
    @State private var baseline: (Link, [String: Link])?
    @State private var reviewCount = 0
    @State private var showHowItWorks = false
    @State private var showGetLink = false
    @State private var isSaving = false
    @State private var notice: String?
    @State private var errorMessage: String?

    private var isDirty: Bool {
        guard let baseline else { return false }
        return baseline.0 != review || baseline.1 != socials
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("tapMobile.reviews.sectionLabel")).font(.caption.bold()).foregroundStyle(Theme.brandBlue)
                    Text(t("tapMobile.reviews.sectionTitle")).font(.title3.bold())
                    Text(t("tapMobile.reviews.sectionBody")).font(.subheadline).foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
            }

            Section {
                Text(t("tapMobile.reviews.googleCardBody")).font(.subheadline).foregroundStyle(.secondary)
                TextField(t("tapMobile.reviews.googleLinkPlaceholder"), text: $review.url)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button(t("tapMobile.reviews.howToGetLink")) { showGetLink = true }.font(.subheadline)
                Toggle(isOn: $review.enabled) {
                    VStack(alignment: .leading) {
                        Text(t("tapMobile.reviews.showOnLandingTitle"))
                        Text(t("tapMobile.reviews.showOnLandingBody")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(t("tapMobile.reviews.googleCardTitle"))
            } footer: {
                Text(t("tapMobile.reviews.googleLinkHint"))
            }

            Section {
                ForEach(Self.platforms, id: \.type) { platform in
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(platform.label, isOn: binding(platform.type, \.enabled))
                        TextField(platform.placeholder, text: binding(platform.type, \.url))
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .font(.subheadline)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text(t("tapMobile.reviews.yourLinksTitle"))
            } footer: {
                Text(t("tapMobile.reviews.yourLinksBody"))
            }

            Section {
                NavigationLink(value: ProfileRoute.reviewInbox) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t("tapMobile.reviews.viewAllReviews"))
                            Text(t("tapMobile.reviews.viewAllReviewsCount", ["count": reviewCount])).font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "star") }
                }
            }
        }
        .navigationTitle(t("tapMobile.reviews.headerTitle"))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showHowItWorks = true } label: { Image(systemName: "lightbulb") }
                    .accessibilityLabel(t("tapMobile.reviews.howItWorksAccessibility"))
                if isDirty {
                    Button(isSaving ? t("tapMobile.reviews.savingButton") : t("tapMobile.reviews.saveButton")) { Task { await save() } }
                        .bold()
                        .disabled(isSaving)
                }
            }
        }
        .sheet(isPresented: $showHowItWorks) {
            HowItWorksSheet(titleKey: "tapMobile.reviews.howItWorksModalTitle", subtitleKey: "tapMobile.reviews.howItWorksModalSubtitle",
                            stepPrefix: "tapMobile.reviews.howItWorksStep", icons: ["heart", "list.bullet", "arrow.right", "shield"])
        }
        .sheet(isPresented: $showGetLink) { GetReviewLinkSheet() }
        .overlay { if store.response == nil { ProgressView().controlSize(.large) } }
        .onChange(of: store.response == nil, initial: true) { _, _ in syncFromStore() }
        .task(id: session.tenantId) {
            guard session.hasTenant else { return }
            reviewCount = (try? await api.reviews(filter: "all", limit: 1))?.total ?? 0
        }
        .alert(t("tapMobile.reviews.savedTitle"), isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(t("mobile.common.done"), role: .cancel) {}
        } message: { Text(notice ?? "") }
        .errorAlert($errorMessage)
    }

    private func binding<T>(_ type: String, _ keyPath: WritableKeyPath<Link, T>) -> Binding<T> {
        Binding(get: { (socials[type] ?? Link())[keyPath: keyPath] },
                set: { var link = socials[type] ?? Link(); link[keyPath: keyPath] = $0; socials[type] = link })
    }

    private func syncFromStore() {
        guard store.response != nil else { return }
        let action = store.action(ofType: "review")
        review = Link(url: action?.url ?? "", enabled: action?.isEnabled ?? false, actionId: action?.id)
        var loaded: [String: Link] = [:]
        for platform in Self.platforms {
            let a = store.action(ofType: platform.type)
            loaded[platform.type] = Link(url: a?.url ?? "", enabled: a?.isEnabled ?? false, actionId: a?.id)
        }
        socials = loaded
        baseline = (review, socials)
    }

    private func save() async {
        let types = Set(["review"] + Self.platforms.map(\.type))
        var actions = store.actionUpdates(excluding: types)
        let base = actions.count
        var appended: [PageConfigActionUpdate] = []
        // Only send links that have a URL or already exist (RN behaviour).
        if review.url.nilIfBlank != nil || review.actionId != nil {
            appended.append(PageConfigActionUpdate(id: review.actionId, actionType: "review", label: "Leave a Review",
                                                   url: review.url.nilIfBlank, sortOrder: base, isEnabled: review.enabled, metadata: nil))
        }
        for platform in Self.platforms {
            guard let link = socials[platform.type], link.url.nilIfBlank != nil || link.actionId != nil else { continue }
            appended.append(PageConfigActionUpdate(id: link.actionId, actionType: platform.type, label: platform.label,
                                                   url: link.url.nilIfBlank, sortOrder: base + appended.count, isEnabled: link.enabled, metadata: nil))
        }
        actions += appended
        isSaving = true
        defer { isSaving = false }
        do {
            try await store.update(PageConfigUpdate(actions: actions), api: api, session: session)
            syncFromStore()
            notice = t("tapMobile.reviews.savedBody")
        } catch {
            errorMessage = t("tapMobile.reviews.errorBody")
        }
    }
}

private struct GetReviewLinkSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Text(t("tapMobile.reviews.getLinkModalSubtitle")).foregroundStyle(.secondary).listRowBackground(Color.clear)
                ForEach(1...4, id: \.self) { step in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(step)").font(.subheadline.bold()).foregroundStyle(.white)
                            .frame(width: 26, height: 26).background(Theme.brandBlue, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t("tapMobile.reviews.getLinkStep\(step)Title")).font(.subheadline.bold())
                            Text(t("tapMobile.reviews.getLinkStep\(step)Desc")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t("tapMobile.reviews.getLinkTipTitle")).font(.subheadline.bold())
                            Text(t("tapMobile.reviews.getLinkTipBody")).font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "lightbulb").foregroundStyle(.orange) }
                } footer: {
                    Text(t("tapMobile.reviews.getLinkSupportText"))
                }
            }
            .navigationTitle(t("tapMobile.reviews.getLinkModalTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(t("mobile.common.done")) { dismiss() } } }
        }
    }
}

// MARK: - Review inbox + detail (reviews/inbox.tsx, reviews/[id].tsx)

struct ReviewInboxView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session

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
                Text(t("tapMobile.reviewsInbox.reviewCount", ["count": total]))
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

// MARK: - Custom links ((profile-stack)/experiences/links.tsx)

/// SF Symbol for each RN (lucide) icon name stored in `metadata.iconName`.
let linkIcons: [String: String] = [
    "Calendar": "calendar", "Ticket": "ticket", "Music": "music.note", "Clock": "clock",
    "UtensilsCrossed": "fork.knife", "Coffee": "cup.and.saucer",
    "ShoppingCart": "cart", "Truck": "truck.box", "Gift": "gift", "Tag": "tag",
    "Globe": "globe", "MapPin": "mappin", "Phone": "phone", "Mail": "envelope", "Info": "info.circle", "Building2": "building.2",
    "Star": "star", "Heart": "heart", "Camera": "camera", "Link2": "link",
]

private let linkIconCategories: [(key: String, icons: [String])] = [
    ("tapMobile.customLinks.categoryBookings", ["Calendar", "Ticket", "Music", "Clock"]),
    ("tapMobile.customLinks.categoryFood", ["UtensilsCrossed", "Coffee"]),
    ("tapMobile.customLinks.categoryShop", ["ShoppingCart", "Truck", "Gift", "Tag"]),
    ("tapMobile.customLinks.categoryInfo", ["Globe", "MapPin", "Phone", "Mail", "Info", "Building2"]),
    ("tapMobile.customLinks.categoryOther", ["Star", "Heart", "Camera", "Link2"]),
]

private let linkPresets: [(value: String, key: String, icon: String)] = [
    ("Book Now", "tapMobile.customLinks.presetBookNow", "Calendar"),
    ("Visit Website", "tapMobile.customLinks.presetVisitWebsite", "Globe"),
    ("Order Online", "tapMobile.customLinks.presetOrderOnline", "ShoppingCart"),
]

private struct LinkItem: Identifiable, Equatable {
    let id = UUID()
    var actionId: String?
    var label: String
    var url: String
    var enabled: Bool
    var iconName: String?

    var symbol: String {
        linkIcons[iconName ?? linkPresets.first { $0.value == label }?.icon ?? "Link2"] ?? "link"
    }
}

/// Adds `https://` when no scheme is given.
private func normalizeURL(_ url: String) -> String {
    let trimmed = url.trimmed
    guard !trimmed.isEmpty else { return trimmed }
    return trimmed.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) != nil ? trimmed : "https://\(trimmed)"
}

struct ExperienceLinksView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(PageConfigStore.self) private var store

    @State private var links: [LinkItem] = []
    @State private var editing: LinkItem?
    @State private var pendingDelete: LinkItem?
    @State private var errorMessage: String?

    private static let linkTypes: Set<String> = ["custom_link", "custom_url"]

    var body: some View {
        List {
            Section {
                Text(t("tapMobile.customLinks.headerSubtitle")).font(.subheadline).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            Section {
                ForEach(links) { link in
                    HStack(spacing: 12) {
                        IconTile(systemImage: link.symbol, color: .secondary, size: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(link.label.nilIfBlank ?? t("tapMobile.customLinks.linkUntitled")).font(.subheadline.weight(.medium))
                            Text(link.url.nilIfBlank ?? t("tapMobile.customLinks.linkNoUrl")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Button { Task { await toggle(link) } } label: {
                            Image(systemName: link.enabled ? "eye" : "eye.slash")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(link.enabled ? t("tapMobile.customLinks.disableLinkA11y") : t("tapMobile.customLinks.enableLinkA11y"))
                    }
                    .opacity(link.enabled ? 1 : 0.6)
                    .contentShape(Rectangle())
                    .onTapGesture { editing = link }
                    .swipeActions {
                        Button(role: .destructive) { pendingDelete = link } label: { Label(t("tapMobile.customLinks.deleteConfirm"), systemImage: "trash") }
                            .accessibilityLabel(t("tapMobile.customLinks.deleteLinkA11y"))
                        Button { editing = link } label: { Label(t("tapMobile.customLinks.editButton"), systemImage: "pencil") }
                            .tint(Theme.brandBlue)
                            .accessibilityLabel(t("tapMobile.customLinks.editLinkA11y"))
                    }
                }
                Button {
                    editing = LinkItem(label: "Visit Website", url: "", enabled: true, iconName: "Globe")
                } label: {
                    Label(t("tapMobile.customLinks.addLinkButton"), systemImage: "plus")
                }
            }
        }
        .navigationTitle(t("tapMobile.customLinks.headerTitle"))
        .overlay {
            if store.response == nil { ProgressView().controlSize(.large) }
            else if links.isEmpty {
                ContentUnavailableView {
                    Label(t("tapMobile.customLinks.emptyTitle"), systemImage: "link")
                } description: { Text(t("tapMobile.customLinks.emptyBody")) } actions: {
                    Button(t("tapMobile.customLinks.addLinkButton")) {
                        editing = LinkItem(label: "Visit Website", url: "", enabled: true, iconName: "Globe")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .onChange(of: store.response == nil, initial: true) { _, _ in syncFromStore() }
        .sheet(item: $editing) { link in
            LinkEditorSheet(link: link) { saved in
                var updated = links
                if let index = updated.firstIndex(where: { $0.id == saved.id }) { updated[index] = saved } else { updated.append(saved) }
                try await persist(updated)
            }
        }
        .confirmationDialog(t("tapMobile.customLinks.deleteAlertTitle"),
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible, presenting: pendingDelete) { link in
            Button(t("tapMobile.customLinks.deleteConfirm"), role: .destructive) {
                Task {
                    do { try await persist(links.filter { $0.id != link.id }) }
                    catch { errorMessage = t("tapMobile.customLinks.errorDelete") }
                }
            }
        } message: { link in
            Text(t("tapMobile.customLinks.deleteAlertBody", ["label": link.label.nilIfBlank ?? t("tapMobile.customLinks.linkUntitled")]))
        }
        .errorAlert($errorMessage)
    }

    private func syncFromStore() {
        links = store.actions.filter { Self.linkTypes.contains($0.actionType) }.map {
            LinkItem(actionId: $0.id, label: $0.label, url: $0.url ?? "", enabled: $0.isEnabled, iconName: $0.metadata?["iconName"]?.stringValue)
        }
    }

    private func toggle(_ link: LinkItem) async {
        var updated = links
        guard let index = updated.firstIndex(where: { $0.id == link.id }) else { return }
        updated[index].enabled.toggle()
        do { try await persist(updated) } catch { errorMessage = t("tapMobile.customLinks.errorUpdate") }
    }

    /// Sends other actions unchanged followed by `newLinks` (as `custom_link`, like RN).
    private func persist(_ newLinks: [LinkItem]) async throws {
        var actions = store.actionUpdates(excluding: Self.linkTypes)
        let base = actions.count
        for (index, link) in newLinks.enumerated() {
            actions.append(PageConfigActionUpdate(
                id: link.actionId, actionType: "custom_link", label: link.label.nilIfBlank ?? "Link",
                url: normalizeURL(link.url).nilIfBlank, sortOrder: base + index, isEnabled: link.enabled,
                metadata: link.iconName.map { .object(["iconName": .string($0)]) }
            ))
        }
        try await store.update(PageConfigUpdate(actions: actions), api: api, session: session)
        syncFromStore()
    }
}

private struct LinkEditorSheet: View {
    @State var link: LinkItem
    let onSave: (LinkItem) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isCustomLabel = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(t("tapMobile.customLinks.editorUrlLabel")) {
                    TextField(t("tapMobile.customLinks.editorUrlPlaceholder"), text: $link.url)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Section(t("tapMobile.customLinks.editorLabelLabel")) {
                    Picker(t("tapMobile.customLinks.editorPresetsToggle"), selection: Binding(
                        get: { isCustomLabel ? "__custom" : link.label },
                        set: { value in
                            if value == "__custom" {
                                isCustomLabel = true
                                if linkPresets.contains(where: { $0.value == link.label }) { link.label = "" }
                            } else if let preset = linkPresets.first(where: { $0.value == value }) {
                                isCustomLabel = false
                                link.label = preset.value
                                link.iconName = preset.icon
                            }
                        }
                    )) {
                        ForEach(linkPresets, id: \.value) { Text(t($0.key)).tag($0.value) }
                        Text(t("tapMobile.customLinks.presetCustom")).tag("__custom")
                    }
                    if isCustomLabel {
                        TextField(t("tapMobile.customLinks.editorCustomPlaceholder"), text: $link.label)
                            .onChange(of: link.label) { _, v in if v.count > 60 { link.label = String(v.prefix(60)) } }
                    }
                }
                Section(t("tapMobile.customLinks.iconPickerTitle")) {
                    ForEach(linkIconCategories, id: \.key) { category in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(t(category.key)).font(.caption).foregroundStyle(.secondary)
                            HStack(spacing: 10) {
                                ForEach(category.icons, id: \.self) { name in
                                    let selected = link.iconName == name
                                    Button { link.iconName = name } label: {
                                        Image(systemName: linkIcons[name] ?? "link")
                                            .frame(width: 38, height: 38)
                                            .foregroundStyle(selected ? Theme.brandBlue : .secondary)
                                            .background(selected ? Theme.brandBlue.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 8))
                                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Theme.brandBlue : .clear))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(name)
                                    .accessibilityAddTraits(selected ? .isSelected : [])
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(link.label.nilIfBlank ?? t("tapMobile.customLinks.linkUntitled"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(t("mobile.common.cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(t("tapMobile.customLinks.editorSaveButton")) { Task { await save() } }
                        .disabled(link.url.nilIfBlank == nil || isSaving)
                }
            }
            .onAppear { isCustomLabel = !linkPresets.contains { $0.value == link.label } }
            .errorAlert($errorMessage)
        }
    }

    private func save() async {
        guard link.url.nilIfBlank != nil else { errorMessage = t("tapMobile.customLinks.errorNoUrl"); return }
        isSaving = true
        defer { isSaving = false }
        var saved = link
        saved.url = normalizeURL(link.url)
        do {
            try await onSave(saved)
            dismiss()
        } catch {
            errorMessage = t("tapMobile.customLinks.errorSave")
        }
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
