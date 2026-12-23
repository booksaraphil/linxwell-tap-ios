import Foundation
import Observation

/// Whether a location's page is live, from `/api/page-live`. The server works out trials, dates
/// and payments; the app only shows `state`.
struct PageLive: Decodable, Equatable {
    enum Tone { case info, good, warning, bad }
    enum Action { case goLive, contact }

    let locationId: String
    /// A state this version doesn't know shows no banner.
    let state: String
    let live: Bool
    let endsAt: String?
    /// Only while live.
    let publicUrl: String?
    /// A path that works for 24 hours without signing in.
    let previewUrl: String
    /// Going live now starts the free month.
    let startsTrial: Bool
    let hasBilling: Bool

    /// The banner's colour. Paying accounts have none: they see "Live" by their name instead.
    var tone: Tone? {
        switch state {
        case "preview": .info
        case "trial": .good
        case "offline", "trial_ending": .warning
        case "trial_grace", "payment_failed", "expired", "paused": .bad
        default: nil
        }
    }

    var action: Action? {
        switch state {
        case "preview", "offline": .goLive
        case "paused": .contact
        default: nil // paying isn't offered in the app: App Store rules on outside payments
        }
    }

    var message: String {
        let key = "tapOwner.pageLive.state.\(state)"
        switch state {
        case "preview" where startsTrial:
            return t("tapOwner.pageLive.previewTrial",
                     default: "Preview: customers can't see this page yet. Your free month starts when you go live.")
        case "preview": return t(key, default: "Preview: customers can't see this page yet.")
        case "offline": return t(key, default: "You've taken this page offline. Customers can't see it.")
        case "paused": return t(key, default: "Your page is paused. Please contact us.")
        case "payment_failed" where !live:
            return t("tapOwner.pageLive.paymentFailedOffline",
                     default: "Payment failed and your pages are offline. Update your card to go live again.")
        case "expired": return offlineMessage
        default: break
        }
        guard let date = Formatting.date(from: endsAt).map({ Formatting.dayMonth($0) }) else {
            return live ? liveMessage : offlineMessage
        }
        // Own keys where the web's wording also says to subscribe.
        let text = switch state {
        case "trial": t(key, default: "Live. Free until {date}.")
        case "trial_ending": t("tapMobile.pageLive.trialEnding", default: "Your free month ends on {date}.")
        case "trial_grace":
            t("tapMobile.pageLive.trialGrace", default: "Your free month has ended. Your pages go offline on {date}.")
        case "payment_failed": t(key, default: "Payment failed. Update your card by {date} to keep your pages live.")
        default: live ? liveMessage : offlineMessage
        }
        return text.replacingOccurrences(of: "{date}", with: date)
    }

    private var liveMessage: String { t("tapOwner.pageLive.state.subscribed", default: "Live. Customers can see this page.") }
    private var offlineMessage: String {
        t("tapMobile.pageLive.offline", default: "Your page is offline. Your design is saved.")
    }

    /// What to open to see the page: the real one while live, otherwise a preview.
    func viewURL(base: String = Configuration.tapWebURL) -> URL? {
        if live, let url = publicUrl?.nilIfBlank { return URL(string: url) }
        return previewUrl.hasPrefix("/") ? URL(string: base + previewUrl) : nil
    }
}

@Observable
@MainActor
final class PageLiveStore {
    private enum Change: String { case goLive = "go_live", offline }
    private struct Body: Encodable { let locationId: String; let action: String }

    private var loaded: PageLive?
    private(set) var isChanging = false
    var errorMessage: String?

    @ObservationIgnored private let api: APIClient
    /// An answer from before a change must not undo it on screen.
    @ObservationIgnored private var requestID = 0

    init(api: APIClient) {
        self.api = api
    }

    /// Nil for guests, while loading, and until the website has this feature.
    /// Never another location's page, so Go live can't publish the wrong one.
    var page: PageLive? {
        guard let loaded, api.session.hasTenant, loaded.locationId == api.session.currentLocationId else { return nil }
        return loaded
    }

    /// Quietly keeps what it has on failure: a banner is not worth an error message.
    func load() async {
        _ = try? await refresh()
    }

    /// The current page, or nil if the website doesn't have this feature yet.
    @discardableResult
    func refresh() async throws -> PageLive? {
        guard api.session.hasTenant, !isChanging else { return page }
        requestID += 1
        let id = requestID
        do {
            let locationId = try await api.currentLocationId()
            let answer: PageLive = try await api.get(queryPath(APIRoutes.PageLive.status, [("locationId", locationId)]))
            if requestID == id { loaded = answer }
            return answer
        } catch let error as APIError where error.statusCode == 404 {
            if requestID == id { loaded = nil }
            return nil
        }
    }

    func goLive() async { await change(.goLive) }
    func takeOffline() async { await change(.offline) }

    private func change(_ change: Change) async {
        guard let page, !isChanging else { return }
        isChanging = true
        requestID += 1
        do {
            loaded = try await api.post(APIRoutes.PageLive.status, body: Body(locationId: page.locationId, action: change.rawValue))
            isChanging = false
        } catch {
            errorMessage = error.localizedDescription
            isChanging = false
            await load() // the refusal may mean the state has changed, such as a trial that ended
        }
    }
}
