import Foundation
import Testing
@testable import LinxwellTapApp

struct LandingPageTests {
    private func action(_ type: String, _ order: Int, id: String? = nil, enabled: Bool = true,
                        url: String? = nil, metadata: JSONValue? = nil) -> PageConfigAction {
        PageConfigAction(id: id ?? type, actionType: type, label: type, url: url, sortOrder: order,
                         isEnabled: enabled, icon: "icon-\(type)", metadata: metadata)
    }

    private let wifi: JSONValue = ["ssid": "Salon", "security": "WPA"]

    private func menu(_ status: String) -> JSONValue { ["menus": .array([["status": .string(status)]])] }

    @Test func buttonsAreWhatCustomersSee() {
        let actions = [
            action("wifi", 4, metadata: wifi), action("loyalty", 1), action("feedback", 2, enabled: false),
            action("review", 0), // switched on, but without a link yet
            action("instagram", 0, url: "https://instagram.com/x"), action("facebook", 5),
            action("custom_link", 3, id: "first", url: "https://a.test"), action("custom_link", 6, id: "second", url: "https://b.test"),
        ]
        #expect(LandingPage.buttons(actions, primaryActionId: nil).map(\.id) == ["loyalty", "first", "wifi"])
        #expect(LandingPage.buttons(actions, primaryActionId: "wifi").map(\.id) == ["wifi", "loyalty", "first"])
        #expect(LandingPage.socialLinks(actions).map(\.id) == ["instagram"]) // Facebook has no link
    }

    @Test func menuShowsOnlyOncePublished() {
        #expect(LandingPage.buttons([action("services", 0, metadata: menu("draft"))], primaryActionId: nil).isEmpty)
        #expect(LandingPage.buttons([action("services", 0, metadata: menu("published"))], primaryActionId: nil).count == 1)
        #expect(LandingPage.buttons([action("services", 0, url: "https://menu.test")], primaryActionId: nil).count == 1)
    }

    @Test func reorderingKeepsEveryActionAndRenumbers() {
        let actions = [action("loyalty", 0), action("instagram", 1), action("wifi", 2, metadata: wifi), action("feedback", 2, enabled: false), action("book", 7, url: "https://b.test")]
        let buttons = LandingPage.sort(LandingPage.buttons(actions, primaryActionId: nil), by: ["book", "loyalty", "wifi"])
        let result = LandingPage.applying(buttons, to: actions)
        #expect(result.map(\.id) == ["book", "instagram", "loyalty", "feedback", "wifi"])
        #expect(result.map(\.sortOrder) == [0, 1, 2, 3, 4])
        #expect(LandingPage.buttons(result, primaryActionId: nil).map(\.id) == ["book", "loyalty", "wifi"])
    }

    @Test func buttonsMissingFromTheOrderGoLast() {
        let buttons = [action("wifi", 0), action("book", 1), action("loyalty", 2)]
        #expect(LandingPage.sort(buttons, by: ["loyalty"]).map(\.id) == ["loyalty", "wifi", "book"])
    }

    @Test func previewLinkMatchesTheWebRoute() {
        #expect(LandingPage.previewURL(experienceId: "abc", isGuest: false, base: "https://x.test")?.absoluteString == "https://x.test/preview?exp=abc")
        #expect(LandingPage.previewURL(experienceId: "abc", isGuest: true, base: "https://x.test")?.absoluteString == "https://x.test/preview?w=abc")
        #expect(LandingPage.previewURL(experienceId: nil, isGuest: false) == nil)
    }

    @Test func darkColoursGetWhiteText() {
        #expect(LandingPage.isDark(hex: "#000000"))
        #expect(LandingPage.isDark(hex: "1E3A5F"))
        #expect(!LandingPage.isDark(hex: "#FFFFFF"))
        #expect(!LandingPage.isDark(hex: nil))
    }

    @Test func brandingSaveClearsFieldsAndSendsActionsOnlyWhenSet() throws {
        var save = BrandingSave(brandColor: nil, tagline: nil, title: "T", logoUrl: nil, coverUrl: nil,
                                backgroundStyle: "default", buttonTint: "dark")
        func body() throws -> [String: Any] {
            try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(save)) as? [String: Any])
        }
        #expect(try body()["brandColor"] is NSNull)
        #expect(try body()["actions"] == nil)
        #expect(try body()["primaryActionId"] == nil)

        save.actions = [PageConfigActionUpdate(action("wifi", 0))]
        let sent = try #require(try body()["actions"] as? [[String: Any]])
        #expect(sent.first?["icon"] as? String == "icon-wifi") // or the server clears it
    }
}
