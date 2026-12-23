import Foundation
import Testing
import UIKit
@testable import LinxwellTapApp

struct PageLinksTests {
    private func action(_ type: String, _ order: Int, id: String? = nil, url: String? = nil) -> PageConfigAction {
        PageConfigAction(id: id ?? type, actionType: type, label: type, url: url, sortOrder: order,
                         isEnabled: true, icon: "icon-\(type)", metadata: ["keep": true])
    }

    @Test(arguments: [
        ("www.nailsdesign.co.uk/book", "custom_link", "https://www.nailsdesign.co.uk/book"),
        (" https://example.com/a?b=c ", "custom_link", "https://example.com/a?b=c"),
        ("@mysalon", "instagram", "https://instagram.com/mysalon"),
        ("@my.salon", "instagram", "https://instagram.com/my.salon"),
        ("mysalon", "tiktok", "https://tiktok.com/@mysalon"),
        ("instagram.com/mysalon", "instagram", "https://instagram.com/mysalon"),
        ("http://www.facebook.com/mysalon", "facebook", "https://www.facebook.com/mysalon"),
        ("g.page/r/abc/review", "review", "https://g.page/r/abc/review"),
    ])
    func addressesAreCompleted(text: String, type: String, expected: String) throws {
        #expect(try PageLinks.address(text, for: type) == expected)
    }

    @Test(arguments: [
        ("", "custom_link", PageLinks.Problem.invalid), ("my site.com", "custom_link", .invalid),
        ("hello", "custom_link", .invalid), ("mailto:a@b.com", "custom_link", .invalid),
        ("javascript:alert(1)", "custom_link", .invalid), ("ftp://example.com", "custom_link", .invalid),
        ("https://google.com@evil.com", "review", .invalid), ("http://example.com", "custom_link", .notSecure),
        ("https://notinstagram.com/x", "instagram", .wrongSite), ("https://trustpilot.com/x", "review", .wrongSite),
        ("mysalon", "review", .invalid),
    ])
    func badAddressesAreRefused(text: String, type: String, problem: PageLinks.Problem) {
        #expect(throws: problem) { try PageLinks.address(text, for: type) }
    }

    @Test func settingALinkKeepsItsPlace() {
        let actions = [action("instagram", 0, url: "https://instagram.com/old"), action("wifi", 1)]
        let changed = PageLinks.setting("https://instagram.com/new", isEnabled: true, type: "instagram", label: "Instagram", in: actions)
        #expect(changed.map(\.id) == ["instagram", "wifi"])
        #expect(changed[0].url == "https://instagram.com/new")
        #expect(changed[0].icon == "icon-instagram")
        #expect(changed[0].sortOrder == 0)

        let cleared = PageLinks.setting(nil, isEnabled: true, type: "instagram", label: "Instagram", in: actions)
        #expect(cleared[0].url == nil)
        #expect(!cleared[0].isEnabled)

        let added = PageLinks.setting("https://youtube.com/@x", isEnabled: true, type: "youtube", label: "YouTube", in: actions)
        #expect(added.last?.actionType == "youtube")
        #expect(added.last?.sortOrder == 2)
        #expect(PageLinks.setting(nil, isEnabled: true, type: "youtube", label: "YouTube", in: actions) == actions)
    }

    @Test func customLinksStayAmongTheOtherButtons() {
        let a = action("custom_link", 0, id: "a"), b = action("custom_url", 2, id: "b"), new = action("custom_link", 0, id: "")
        let actions = [a, action("wifi", 1), b, action("loyalty", 3)]
        func ids(_ links: [PageConfigAction]) -> [String] { PageLinks.replacingCustomLinks(with: links, in: actions).map(\.id) }
        #expect(ids([b, a]) == ["b", "wifi", "a", "loyalty"])
        #expect(ids([b]) == ["b", "wifi", "loyalty"])
        #expect(ids([a, b, new]) == ["a", "wifi", "b", "loyalty", ""])
        #expect(ids([]) == ["wifi", "loyalty"])
        #expect(PageLinks.replacingCustomLinks(with: [b], in: actions).map(\.sortOrder) == [0, 1, 2])
    }

    @Test func removedActionsAreDeletedOnTheServer() throws {
        let current = [action("wifi", 0), action("custom_link", 1)]
        let sent = PageConfigActionUpdate.deletingMissing([PageConfigActionUpdate(current[0])], from: current)
        let body = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(sent)) as? [[String: Any]])
        #expect(body.count == 2)
        #expect(body[0]["_delete"] == nil)
        #expect(body[1]["id"] as? String == "custom_link")
        #expect(body[1]["_delete"] as? Bool == true)
        #expect(PageConfigActionUpdate.deletingMissing(current.map { PageConfigActionUpdate($0) }, from: current).count == 2)
    }

    @Test @MainActor func guestLinksWithoutAnIdAreRead() {
        let draft: JSONValue = [
            ["id": "a", "actionType": "wifi", "label": "Wi-Fi", "sortOrder": 0, "isEnabled": true],
            ["actionType": "custom_link", "label": "Book Now", "url": "https://x.test", "sortOrder": 1, "isEnabled": true],
        ]
        let actions = PageConfigStore.guestActions(draft)
        #expect(actions.map(\.actionType) == ["wifi", "custom_link"])
        #expect(actions[0].id == "a")
        #expect(!actions[1].id.isEmpty)
    }

    @Test func iconFollowsThePresetUntilChosen() {
        var style = CustomLinkStyle()
        #expect(style.label == nil)
        style.preset = "Book Now"
        #expect(style.iconName == "Calendar")
        style.text = "Reserve"
        #expect(style.label == "Reserve")
        style.icon = "Star"
        #expect(style.iconName == "Star")

        #expect(CustomLinkStyle(label: "Book Now", iconName: "Calendar").icon == nil)
        #expect(CustomLinkStyle(label: "Book Now", iconName: "Star").icon == "Star")
        #expect(CustomLinkStyle(label: "Our menu", iconName: nil).text == "Our menu")
    }

    @Test func iconsExist() {
        for name in ["GoogleLogo", "InstagramLogo", "FacebookLogo", "TikTokLogo", "YouTubeLogo"] {
            #expect(UIImage(named: name) != nil, "\(name)")
        }
        for symbol in linkIcons.values { #expect(UIImage(systemName: symbol) != nil, "\(symbol)") }
    }
}
