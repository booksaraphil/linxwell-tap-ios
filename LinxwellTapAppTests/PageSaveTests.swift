import Foundation
import Testing
@testable import LinxwellTapApp

/// Keeps what is saved the way the website does, so a save can be read back.
private final class FakePage: @unchecked Sendable {
    private let lock = NSLock()
    private var branding: [String: Any] = ["backgroundStyle": "default", "buttonTint": "auto"]
    private var actions: [[String: Any]] = [
        ["id": "w", "actionType": "wifi", "label": "Wi-Fi", "sortOrder": 0, "isEnabled": true, "metadata": ["ssid": "Salon", "security": "WPA"]],
        ["id": "b", "actionType": "book", "label": "Book", "url": "https://book.test", "sortOrder": 1, "isEnabled": true],
    ]
    /// Fields the database refuses while the server still says "saved".
    var refused: Set<String> = []
    var failsReading = false

    func answer(_ seen: LoyaltyStub.Seen) -> LoyaltyStub.Reply {
        lock.withLock {
            guard seen.path == "/api/tap/page-config" else { return (200, "{}") }
            if seen.method == "PUT", let body = seen.body as? [String: Any] {
                for (key, value) in body where key != "actions" && !refused.contains(key) { branding[key] = value }
                for sent in body["actions"] as? [[String: Any]] ?? [] where !refused.contains("actions") {
                    var action = sent
                    let id = sent["id"] as? String ?? "new-\(actions.count)"
                    action["id"] = id
                    actions.removeAll { $0["id"] as? String == id }
                    if sent["_delete"] as? Bool != true { actions.append(action) }
                }
            } else if failsReading {
                return (500, "{}")
            }
            var experience = branding
            experience["id"] = "loc-2"
            experience["name"] = "Two"
            if !(branding["title"] is String) { experience["title"] = "Two" }
            let page: [String: Any] = ["config": ["actions": actions, "primaryActionId": branding["primaryActionId"] ?? NSNull()], "experience": experience]
            return (200, String(decoding: try! JSONSerialization.data(withJSONObject: page), as: UTF8.self))
        }
    }
}

/// In the same suite as the loyalty tests: they share its stub, so must not run alongside them.
extension LoyaltyRequestTests {
    private var design: BrandingSave {
        BrandingSave(brandColor: "#1E3A5F", tagline: "Nails", title: "Glow", logoUrl: "https://i.test/l.jpg",
                     coverUrl: "https://i.test/c.jpg", backgroundStyle: "editorial", buttonTint: "dark")
    }

    private func open(_ page: FakePage) async -> PageConfigStore {
        reply(page.answer)
        let store = PageConfigStore()
        await store.load(api: api, session: session)
        return store
    }

    @Test func everyDesignSettingComesBackAfterSaving() async throws {
        let page = FakePage()
        let store = await open(page)
        var save = design
        let order = LandingPage.sort(LandingPage.buttons(store.actions, primaryActionId: nil), by: ["book", "wifi"])
        save.actions = LandingPage.applying(order, to: store.actions).map { PageConfigActionUpdate($0) }
        try await store.saveBranding(save, api: api, session: session)

        let reopened = PageConfigStore()
        await reopened.load(api: api, session: session)
        let saved = try #require(reopened.experience)
        #expect(saved.brandColor == "#1E3A5F")
        #expect(saved.tagline == "Nails")
        #expect(saved.title == "Glow")
        #expect(saved.logoUrl == "https://i.test/l.jpg")
        #expect(saved.coverUrl == "https://i.test/c.jpg")
        #expect(saved.backgroundStyle == "editorial")
        #expect(saved.buttonTint == "dark")
        #expect(LandingPage.buttons(reopened.actions, primaryActionId: nil).map(\.id) == ["b", "w"])
    }

    @Test func clearedSettingsStayCleared() async throws {
        let store = await open(FakePage())
        try await store.saveBranding(design, api: api, session: session)
        try await store.saveBranding(BrandingSave(backgroundStyle: "default", buttonTint: "auto"), api: api, session: session)
        #expect(store.experience?.brandColor == nil)
        #expect(store.experience?.logoUrl == nil)
        #expect(store.experience?.tagline == nil)
        #expect(store.experience?.title == "Two") // back to the location's name
    }

    @Test func newLinksReachThePreview() async throws {
        let store = await open(FakePage())
        var actions = PageLinks.setting("https://g.page/x", isEnabled: true, type: "review", label: "Review", in: store.actions)
        actions = PageLinks.setting("https://instagram.com/x", isEnabled: true, type: "instagram", label: "Instagram", in: actions)
        try await store.saveActions(actions, api: api, session: session)
        #expect(LandingPage.buttons(store.actions, primaryActionId: nil).map(\.actionType) == ["wifi", "book", "review"])
        #expect(LandingPage.socialLinks(store.actions).map(\.url) == ["https://instagram.com/x"])
    }

    @Test(arguments: ["brandColor", "tagline", "title", "logoUrl", "coverUrl", "backgroundStyle", "buttonTint"])
    func aRefusedSettingIsNotReportedAsSaved(field: String) async {
        let page = FakePage()
        page.refused = [field]
        let store = await open(page)
        await #expect(throws: PageSaveError.notKept) { try await store.saveBranding(self.design, api: self.api, session: self.session) }
    }

    @Test func aRefusedLinkIsNotReportedAsSaved() async {
        let page = FakePage()
        page.refused = ["actions"]
        let store = await open(page)
        let actions = PageLinks.setting("https://g.page/x", isEnabled: true, type: "review", label: "Review", in: store.actions)
        await #expect(throws: PageSaveError.notKept) { try await store.saveActions(actions, api: self.api, session: self.session) }
    }

    @Test func aSaveThatCannotBeReadBackSaysSo() async {
        let page = FakePage()
        let store = await open(page)
        page.failsReading = true
        await #expect(throws: PageSaveError.unconfirmed) { try await store.saveBranding(self.design, api: self.api, session: self.session) }
    }
}
