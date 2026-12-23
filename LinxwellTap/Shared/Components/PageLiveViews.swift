import SwiftUI

private extension PageLive.Tone {
    var color: Color {
        switch self {
        case .info: Theme.brandBlue
        case .good: .green
        case .warning: .orange
        case .bad: .red
        }
    }

    var icon: String {
        switch self {
        case .info: "eye"
        case .good: "checkmark.circle.fill"
        case .warning: "exclamationmark.circle.fill"
        case .bad: "exclamationmark.triangle.fill"
        }
    }
}

/// Above the tabs on every screen. Can't be dismissed.
struct PageLiveBanner: View {
    @Environment(PageLiveStore.self) private var store
    @Environment(SessionStore.self) private var session
    @State private var showSignUp = false

    var body: some View {
        Group {
            if session.isGuest {
                bar(.info, t("tapOwner.pageLive.guest", default: "Preview only. Sign up to save your page.")) {
                    Button(t("tapOwner.pageLive.signUp", default: "Sign up")) { showSignUp = true }
                }
            } else if let page = store.page, let tone = page.tone {
                bar(tone, page.message) { PageLiveButton(page: page) }
            }
        }
        .sheet(isPresented: $showSignUp) { GuestSignInSheet(startsWithSignUp: true) }
    }

    private func bar(_ tone: PageLive.Tone, _ text: String, @ViewBuilder button: () -> some View) -> some View {
        HStack(spacing: 12) {
            Label { Text(text) } icon: { Image(systemName: tone.icon).foregroundStyle(tone.color) }
                .font(.footnote.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading)
            button()
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(tone.color.opacity(0.14), ignoresSafeAreaEdges: .top)
        .background(Color(uiColor: .systemBackground), ignoresSafeAreaEdges: .top)
        .overlay(alignment: .bottom) { Divider() }
    }
}

private struct PageLiveButton: View {
    let page: PageLive
    @Environment(PageLiveStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch page.action {
        case .goLive:
            Button { Task { await store.goLive() } } label: {
                if store.isChanging { ProgressView() } else { Text(t("tapOwner.pageLive.goLive", default: "Go live")) }
            }
            .disabled(store.isChanging)
        case .contact:
            Button(t("tapOwner.pageLive.contact", default: "Contact us")) {
                if let url = URL(string: "mailto:hello@linxwell.co.uk?subject=My%20page%20is%20paused") { openURL(url) }
            }
        case nil:
            EmptyView()
        }
    }
}

/// Profile: the page's status and link, with Go live and Take offline.
struct PageLiveSection: View {
    @Environment(PageLiveStore.self) private var store
    @State private var confirmOffline = false

    private var takeOffline: String { t("tapOwner.pageLive.takeOffline", default: "Take offline") }

    var body: some View {
        if let page = store.page {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(t("tapOwner.pageLive.cardTitle", default: "Your page")).font(.headline)
                        Spacer()
                        if page.live { StatusPill(label: PageLiveSection.badge, variant: .success) }
                    }
                    Text(page.message).font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
                if page.live, let url = page.viewURL() {
                    Link(destination: url) { Text(url.absoluteString).font(.subheadline).lineLimit(1) }
                        .accessibilityLabel(t("tapOwner.pageLive.viewPage", default: "View page"))
                }
                if page.action != nil {
                    PageLiveButton(page: page).fontWeight(.semibold)
                }
                if page.live {
                    Button(takeOffline, role: .destructive) { confirmOffline = true }
                        .disabled(store.isChanging)
                        .confirmationDialog(takeOffline, isPresented: $confirmOffline, titleVisibility: .visible) {
                            Button(takeOffline, role: .destructive) { Task { await store.takeOffline() } }
                            Button(t("mobile.common.cancel"), role: .cancel) {}
                        } message: {
                            Text(t("tapOwner.pageLive.offlineConfirm",
                                   default: "Customers won't be able to open this page, including from your Taps and QR codes. Your free month or subscription keeps running. You can go live again at any time."))
                        }
                }
                if page.hasBilling {
                    NavigationLink(value: ProfileRoute.settings) {
                        Text(t("tapOwner.pageLive.manageBilling", default: "Manage billing"))
                    }
                }
            }
        }
    }

    static var badge: String { t("tapOwner.pageLive.badge", default: "Live") }
}
