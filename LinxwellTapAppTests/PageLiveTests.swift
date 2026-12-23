import Foundation
import Testing
@testable import LinxwellTapApp

/// In the same suite as the loyalty tests: they share its stub, so must not run alongside them.
extension LoyaltyRequestTests {
    nonisolated private static func answer(_ state: String, live: Bool, location: String = "loc-2", trial: Bool = false,
                                           endsAt: String? = "2027-01-22T12:00:00.000Z") -> String {
        let end = endsAt.map { "\"\($0)\"" } ?? "null"
        let link = live ? #""https://x.test/abc""# : "null"
        return #"{"locationId":"\#(location)","state":"\#(state)","live":\#(live),"endsAt":\#(end),"publicUrl":\#(link),"qrUrl":null,"previewUrl":"/preview?token=1","startsTrial":\#(trial),"hasBilling":false}"#
    }

    private func page(_ state: String, live: Bool, trial: Bool = false, endsAt: String? = "2027-01-22T12:00:00.000Z") throws -> PageLive {
        try JSONDecoder().decode(PageLive.self, from: Data(Self.answer(state, live: live, trial: trial, endsAt: endsAt).utf8))
    }

    @Test func bannersFollowTheServersState() throws {
        let date = Formatting.dayMonth(try #require(Formatting.date(from: "2027-01-22T12:00:00.000Z")))
        #expect(try page("trial", live: true).message == "Live. Free until \(date).")
        #expect(try page("preview", live: false, trial: true).message.contains("free month starts"))
        #expect(try page("preview", live: false).action == .goLive)
        #expect(try page("offline", live: false).action == .goLive)
        #expect(try page("paused", live: false).action == .contact)
        #expect(try page("subscribed", live: true).tone == nil)
        #expect(try page("something_new", live: false).tone == nil)
        #expect(try page("payment_failed", live: false).message.contains("are offline"))
    }

    @Test func payingIsNeverOffered() throws {
        for state in ["trial", "trial_ending", "trial_grace", "payment_failed", "expired"] {
            let page = try page(state, live: state != "expired")
            #expect(page.action == nil)
            #expect(!page.message.localizedCaseInsensitiveContains("subscribe"))
            #expect(!page.message.contains("{date}"))
        }
    }

    @Test func viewingOpensTheLivePageOrAPreview() throws {
        #expect(try page("trial", live: true).viewURL(base: "https://w.test")?.absoluteString == "https://x.test/abc")
        #expect(try page("preview", live: false).viewURL(base: "https://w.test")?.absoluteString == "https://w.test/preview?token=1")
    }

    @Test func goingLiveNamesThePageAndShowsTheAnswer() async throws {
        reply { $0.method == "GET" ? (200, Self.answer("preview", live: false)) : (200, Self.answer("trial", live: true)) }
        let store = PageLiveStore(api: api)
        await store.load()
        #expect(sent.last?.query == "locationId=loc-2")
        await store.goLive()
        #expect(sent.last?.body == ["locationId": "loc-2", "action": "go_live"])
        #expect(store.page?.state == "trial")
        await store.takeOffline()
        #expect(sent.last?.body == ["locationId": "loc-2", "action": "offline"])
    }

    @Test func anotherLocationsPageIsNeverShownOrPublished() async {
        reply { _ in (200, Self.answer("preview", live: false)) }
        let store = PageLiveStore(api: api)
        await store.load()
        session.selectLocation("loc-1")
        #expect(store.page == nil)
        await store.goLive()
        #expect(!sent.contains { $0.method == "POST" })
    }

    @Test func aRefusalShowsTheReasonAndReloads() async {
        reply { $0.method == "GET" ? (200, Self.answer("preview", live: false)) : (402, #"{"error":"Your free month has ended.","code":"subscription_required"}"#) }
        let store = PageLiveStore(api: api)
        await store.load()
        await store.goLive()
        #expect(store.errorMessage == "Your free month has ended.")
        #expect(!store.isChanging)
        #expect(sent.last?.method == "GET")
    }

    @Test func nothingShowsUntilTheWebsiteHasIt() async throws {
        reply { _ in (404, "<html></html>") }
        let store = PageLiveStore(api: api)
        #expect(try await store.refresh() == nil)
        #expect(store.page == nil)
        #expect(store.errorMessage == nil)
    }

    @Test func guestsNeverAskTheServer() async {
        session.clearSession()
        session.setGuestSession(token: "guest", workspaceId: nil)
        await PageLiveStore(api: api).load()
        #expect(LoyaltyStub.seen.isEmpty)
    }
}
