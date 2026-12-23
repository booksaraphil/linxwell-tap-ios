import Foundation

/// Rules for the links an owner puts on the landing page: Google review, socials, custom links.
enum PageLinks {
    enum Problem: Error, Equatable { case invalid, notSecure, wrongSite }

    static let customTypes: Set<String> = ["custom_link", "custom_url"]

    /// Sites the server accepts for each action type (web `url-validation.ts`).
    private static let sites: [String: [String]] = [
        "review": ["google.com", "google.co.uk", "g.page", "maps.app.goo.gl"],
        "instagram": ["instagram.com"],
        "facebook": ["facebook.com", "fb.com", "fb.me"],
        "tiktok": ["tiktok.com"],
        "youtube": ["youtube.com", "youtu.be"],
    ]
    private static let profiles = [
        "instagram": "https://instagram.com/", "facebook": "https://facebook.com/",
        "tiktok": "https://tiktok.com/@", "youtube": "https://youtube.com/@",
    ]

    /// Full address for what the owner typed: a link with or without `https://`, or a
    /// social name such as `@mysalon`.
    static func address(_ text: String, for type: String) throws -> String {
        var text = text.trimmed
        guard !text.isEmpty, text.count <= 2048, text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { throw Problem.invalid }
        if let profile = profiles[type], text.hasPrefix("@") || text.rangeOfCharacter(from: CharacterSet(charactersIn: "./:")) == nil {
            text = profile + text.drop { $0 == "@" }
        }
        if text.range(of: "://") == nil { text = "https://\(text)" }
        let sites = sites[type]
        // These sites all have https, so an old http link can simply be upgraded.
        if sites != nil, text.lowercased().hasPrefix("http://") { text = "https://" + text.dropFirst(7) }

        guard let url = URLComponents(string: text), let host = url.host?.lowercased(), host.contains("."),
              !host.hasPrefix("."), !host.hasSuffix("."), url.user == nil, url.password == nil else { throw Problem.invalid }
        guard url.scheme?.lowercased() == "https" else {
            throw url.scheme?.lowercased() == "http" ? Problem.notSecure : Problem.invalid
        }
        if let sites, !sites.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) { throw Problem.wrongSite }
        return text
    }

    /// `actions` with the link of `type` changed where it stands, or added last.
    /// No `url` clears the link and takes it off the page.
    static func setting(_ url: String?, isEnabled: Bool, type: String, label: String, in actions: [PageConfigAction]) -> [PageConfigAction] {
        var actions = actions
        if let index = actions.firstIndex(where: { $0.actionType == type }) {
            actions[index].url = url
            actions[index].isEnabled = isEnabled && url != nil
        } else if let url {
            actions.append(PageConfigAction(id: "", actionType: type, label: label, url: url,
                                            sortOrder: (actions.map(\.sortOrder).max() ?? -1) + 1,
                                            isEnabled: isEnabled, icon: nil, metadata: nil))
        }
        return actions
    }

    /// `actions` with its custom links replaced by `links`. They fill the places custom links
    /// had among the other buttons; extra ones go last.
    static func replacingCustomLinks(with links: [PageConfigAction], in actions: [PageConfigAction]) -> [PageConfigAction] {
        var remaining = links[...]
        var result = LandingPage.sorted(actions).compactMap { action in
            customTypes.contains(action.actionType) ? remaining.popFirst() : action
        }
        result += remaining
        for index in result.indices { result[index].sortOrder = index }
        return result
    }
}

/// Button text and icon of a custom link.
struct CustomLinkStyle: Equatable {
    static let presets: [(value: String, key: String, icon: String)] = [
        ("Book Now", "tapMobile.customLinks.presetBookNow", "Calendar"),
        ("Visit Website", "tapMobile.customLinks.presetVisitWebsite", "Globe"),
        ("Order Online", "tapMobile.customLinks.presetOrderOnline", "ShoppingCart"),
    ]
    static let maxTextLength = 60

    var preset: String?
    /// Replaces the preset's text.
    var text = ""
    /// nil picks the icon from the preset.
    var icon: String?

    var label: String? { text.nilIfBlank ?? preset }
    var automaticIcon: String { Self.automaticIcon(for: preset) }
    var iconName: String { icon ?? automaticIcon }

    init() {}

    init(label: String, iconName: String?) {
        if Self.presets.contains(where: { $0.value == label }) { preset = label } else { text = label }
        icon = iconName == automaticIcon ? nil : iconName
    }

    static func automaticIcon(for label: String?) -> String {
        presets.first { $0.value == label }?.icon ?? "Globe"
    }
}
