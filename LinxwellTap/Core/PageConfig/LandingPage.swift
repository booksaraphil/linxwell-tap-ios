import Foundation

/// What customers see on the public landing page. Mirrors the web app's rules
/// (`(customer)/[publicId]/page.tsx`), so the in-app preview and reorder list match it.
enum LandingPage {
    /// Shown as icons under the buttons, not as buttons.
    static let socialTypes: Set<String> = ["instagram", "facebook", "tiktok", "youtube"]
    /// Page background when no brand colour has been picked.
    static let defaultBackgroundHex = "#F5F6F8"
    static let maxTaglineLength = 120

    /// The page's buttons, top to bottom. The primary action always comes first.
    static func buttons(_ actions: [PageConfigAction], primaryActionId: String?) -> [PageConfigAction] {
        var buttons = visible(actions).filter { !socialTypes.contains($0.actionType) }
        if let primaryActionId, let index = buttons.firstIndex(where: { $0.id == primaryActionId }) {
            buttons.insert(buttons.remove(at: index), at: 0)
        }
        return buttons
    }

    static func socialLinks(_ actions: [PageConfigAction]) -> [PageConfigAction] {
        visible(actions).filter { socialTypes.contains($0.actionType) && $0.url?.nilIfBlank != nil }
    }

    /// Sorts buttons by a list of action types (each type appears once on the page).
    /// Types missing from `order` go last.
    static func sort(_ buttons: [PageConfigAction], by order: [String]) -> [PageConfigAction] {
        func rank(_ action: PageConfigAction) -> Int { order.firstIndex(of: action.actionType) ?? order.count }
        return buttons.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }

    /// Every action, renumbered so `buttons` appear in the given order. Actions that aren't
    /// buttons (disabled, social links) keep their place around them.
    static func applying(_ buttons: [PageConfigAction], to actions: [PageConfigAction]) -> [PageConfigAction] {
        var remaining = buttons[...]
        return sorted(actions).enumerated().map { index, action in
            var action = buttons.contains(action) ? remaining.removeFirst() : action
            action.sortOrder = index
            return action
        }
    }

    /// Public preview: `?exp=<location id>`, or `?w=<workspace id>` for a guest's draft.
    static func previewURL(experienceId: String?, isGuest: Bool, base: String = Configuration.tapWebURL) -> URL? {
        guard let id = experienceId?.nilIfBlank else { return nil }
        return URL(string: "\(base)/preview?\(isGuest ? "w" : "exp")=\(id.queryEncoded)")
    }

    /// Whether white text reads better than the page's dark text on this colour (web `isDarkHex`).
    static func isDark(hex: String?) -> Bool {
        let digits = (hex ?? "").trimmed.replacingOccurrences(of: "#", with: "")
        guard digits.count == 6, let value = UInt(digits, radix: 16) else { return false }
        func channel(_ shift: UInt) -> Double {
            let c = Double((value >> shift) & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0) < 0.23
    }

    /// Actions by position.
    static func sorted(_ actions: [PageConfigAction]) -> [PageConfigAction] {
        actions.enumerated()
            .sorted { ($0.element.sortOrder, $0.offset) < ($1.element.sortOrder, $1.offset) }
            .map(\.element)
    }

    /// Enabled actions, first of each type only. A menu shows once one of its menus is published.
    private static func visible(_ actions: [PageConfigAction]) -> [PageConfigAction] {
        var seen = Set<String>()
        return sorted(actions).filter { action in
            action.isEnabled && isSetUp(action) && !isUnpublishedMenu(action) && seen.insert(action.actionType).inserted
        }
    }

    /// The live page leaves out buttons that have nowhere to go (web `isActionConfigured`).
    private static func isSetUp(_ action: PageConfigAction) -> Bool {
        let hasURL = action.url?.nilIfBlank != nil
        func text(_ key: String) -> String? { action.metadata?[key]?.stringValue?.nilIfBlank }
        switch action.actionType {
        case "review", "website", "custom_link", "custom_url": return hasURL
        case "book": return hasURL || text("source") == "linxwell" || (text("source") == "custom" && text("customUrl") != nil)
        case "wifi": return text("ssid") != nil && text("security") != nil
        default: return true
        }
    }

    private static func isUnpublishedMenu(_ action: PageConfigAction) -> Bool {
        guard action.actionType == "services" else { return false }
        let menus = action.metadata?["menus"]?.arrayValue ?? []
        guard action.metadata?["source"]?.stringValue == "linxwell" || !menus.isEmpty else { return false }
        return !menus.contains { $0["status"]?.stringValue == "published" }
    }
}
