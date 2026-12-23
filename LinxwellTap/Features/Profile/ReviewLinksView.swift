import SwiftUI

// MARK: - Google reviews + social links ((profile-stack)/reviews/index.tsx)

struct ReviewsListView: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(PageConfigStore.self) private var store

    private struct Link: Equatable {
        var url = ""
        var isEnabled = true
    }

    /// Landing-page label, also the brand's name except for reviews.
    private static let labels = [
        "review": "Leave a Review", "instagram": "Instagram", "facebook": "Facebook",
        "tiktok": "TikTok", "youtube": "YouTube",
    ]
    private static let socials = ["instagram", "facebook", "youtube", "tiktok"]

    @State private var links: [String: Link] = [:]
    @State private var baseline: [String: Link]?
    @State private var reviewCount = 0
    @State private var showHowItWorks = false
    @State private var showGetLink = false
    @State private var isSaving = false
    @State private var notice: String?
    @State private var errorMessage: String?
    @FocusState private var focus: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                header
                reviewCard
                socialCard
                inboxLink
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.backgroundPrimary)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showHowItWorks = true } label: { Image(systemName: "info.circle") }
                    .accessibilityLabel(t("tapMobile.reviews.howItWorksAccessibility"))
                Button { Task { await save() } } label: {
                    if isSaving { ProgressView() } else { Text(t("tapMobile.reviews.saveButton")).fontWeight(.semibold) }
                }
                .disabled(isSaving || baseline == nil || links == baseline)
            }
        }
        .sheet(isPresented: $showHowItWorks) {
            HowItWorksSheet(titleKey: "tapMobile.reviews.howItWorksModalTitle", subtitleKey: "tapMobile.reviews.howItWorksModalSubtitle",
                            stepPrefix: "tapMobile.reviews.howItWorksStep", icons: ["heart", "list.bullet", "arrow.right", "shield"])
        }
        .sheet(isPresented: $showGetLink) { GetReviewLinkSheet() }
        .overlay { if store.response == nil { ProgressView().controlSize(.large) } }
        .onChange(of: store.experience?.id, initial: true) { _, _ in syncFromStore() }
        .tracksUnsavedEdits(baseline != nil && links != baseline)
        .task(id: session.tenantId) {
            guard session.hasTenant else { return }
            reviewCount = (try? await api.reviews(filter: "all", limit: 1))?.total ?? 0
        }
        .alert(t("tapMobile.reviews.savedTitle"), isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button(t("mobile.common.done"), role: .cancel) {}
        } message: { Text(notice ?? "") }
        .errorAlert($errorMessage)
    }

    // MARK: Parts

    private var header: some View {
        VStack(spacing: 14) {
            Image(systemName: "hand.thumbsup.fill")
                .font(.system(size: 34))
                .foregroundStyle(.yellow)
                .frame(width: 84, height: 84)
                .background(.yellow.opacity(0.18), in: Circle())
                .accessibilityHidden(true)
            Text(t("tapMobile.reviews.pageTitle", default: "Google Review & social links"))
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(t("tapMobile.reviews.sectionBody")).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var reviewCard: some View {
        card(title: t("tapMobile.reviews.googleLinkLabel"), detail: t("tapMobile.reviews.googleCardBody")) {
            BrandIcon(type: "review", size: 26)
        } content: {
            field("review", prompt: t("tapMobile.reviews.googleLinkPlaceholder"))
            Button { showGetLink = true } label: {
                Label(t("tapMobile.reviews.howToGetLink"), systemImage: "questionmark.circle").font(.subheadline)
            }
            .tint(Theme.brandBlue)
            if link("review").wrappedValue.url.nilIfBlank != nil {
                Divider()
                Toggle(isOn: link("review").isEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t("tapMobile.reviews.showOnLandingTitle")).font(.subheadline.weight(.medium))
                        Text(t("tapMobile.reviews.showOnLandingBody")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var socialCard: some View {
        card(title: t("tapMobile.reviews.yourLinksTitle"),
             detail: t("tapMobile.reviews.yourLinksIconsBody", default: "These appear as icons below the main buttons on your landing page.")) {
            Image(systemName: "globe").font(.system(size: 24)).foregroundStyle(Theme.brandBlue)
        } content: {
            ForEach(Self.socials, id: \.self) { type in
                field(type, prompt: Self.labels[type] ?? type, showsIcon: true)
            }
        }
    }

    private var inboxLink: some View {
        NavigationLink(value: ProfileRoute.reviewInbox) {
            HStack(spacing: 12) {
                Image(systemName: "star").foregroundStyle(Theme.brandBlue)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t("tapMobile.reviews.viewAllReviews")).foregroundStyle(Theme.textPrimary)
                    Text(t("tapMobile.reviews.viewAllReviewsCount", ["count": reviewCount])).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(16)
            .background(Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }

    private func card(title: String, detail: String, @ViewBuilder icon: () -> some View,
                      @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                icon().accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.backgroundSecondary, in: RoundedRectangle(cornerRadius: 20))
    }

    private func field(_ type: String, prompt: String, showsIcon: Bool = false) -> some View {
        let link = link(type)
        let name = Self.labels[type] ?? type
        return HStack(spacing: 12) {
            if showsIcon { BrandIcon(type: type, size: 26).accessibilityHidden(true) }
            TextField(prompt, text: link.url)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                .focused($focus, equals: type)
                .submitLabel(.done)
                .accessibilityLabel(type == "review" ? t("tapMobile.reviews.googleLinkLabel") : name)
            if showsIcon, link.wrappedValue.url.nilIfBlank != nil {
                let isEnabled = link.wrappedValue.isEnabled
                Button { link.wrappedValue.isEnabled.toggle() } label: {
                    Image(systemName: isEnabled ? "eye" : "eye.slash").foregroundStyle(isEnabled ? Theme.brandBlue : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(name): \(t("tapMobile.reviews.showOnLandingTitle"))")
                .accessibilityAddTraits(isEnabled ? .isSelected : [])
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 54)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(focus == type ? Theme.brandBlue : Color(uiColor: .systemGray3)))
        .contentShape(Rectangle())
        .onTapGesture { focus = type }
    }

    // MARK: Data

    private func link(_ type: String) -> Binding<Link> {
        Binding(get: { links[type] ?? Link() }, set: { links[type] = $0 })
    }

    private func syncFromStore() {
        guard store.response != nil else { return }
        var loaded: [String: Link] = [:]
        for type in Self.labels.keys {
            let action = store.action(ofType: type)
            let url = action?.url?.nilIfBlank
            // A newly typed social link shows straight away; the review button is a separate choice.
            loaded[type] = Link(url: url ?? "", isEnabled: url == nil ? type != "review" : action?.isEnabled ?? false)
        }
        links = loaded
        baseline = loaded
    }

    private func save() async {
        focus = nil
        var actions = store.actions
        for type in ["review"] + Self.socials {
            guard let link = links[type], link != baseline?[type] else { continue }
            var url = link.url.nilIfBlank
            // Leave an address the owner didn't touch alone, even if it breaks today's rules.
            if let text = url, link.url != baseline?[type]?.url {
                do { url = try PageLinks.address(text, for: type) } catch {
                    errorMessage = message(for: type)
                    return
                }
            }
            actions = PageLinks.setting(url, isEnabled: link.isEnabled, type: type, label: Self.labels[type] ?? type, in: actions)
        }
        isSaving = true
        defer { isSaving = false }
        do {
            try await store.saveActions(actions, api: api, session: session)
            syncFromStore()
            notice = t("tapMobile.reviews.savedBody")
        } catch {
            errorMessage = PageSaveError.message(for: error, otherwise: "tapMobile.reviews.errorBody")
        }
    }

    private func message(for type: String) -> String {
        if type == "review" {
            return t("tapMobile.reviews.errorGoogleLink", default: "That isn't a Google review link. Tap \"How to get your link\" to find yours.")
        }
        return t("tapMobile.reviews.errorSocialLink", default: "Check your {{name}} link. It should be your {{name}} page's address or your @name.")
            .replacingOccurrences(of: "{{name}}", with: Self.labels[type] ?? type)
    }
}

/// Full-colour brand icon, the same artwork as the live page.
struct BrandIcon: View {
    let type: String
    let size: CGFloat

    var body: some View {
        Image(Self.assets[type] ?? "GoogleLogo").resizable().scaledToFit().frame(width: size, height: size)
    }

    private static let assets = [
        "review": "GoogleLogo", "instagram": "InstagramLogo", "facebook": "FacebookLogo",
        "tiktok": "TikTokLogo", "youtube": "YouTubeLogo",
    ]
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
