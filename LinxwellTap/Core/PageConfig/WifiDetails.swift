import Foundation

/// Guest Wi-Fi as the owner edits it.
struct WifiDetails: Equatable {
    /// The only types the server accepts; `WPA` covers WPA2.
    enum Security: String, CaseIterable, Identifiable {
        case wpa2 = "WPA", wpa3 = "WPA3", open = "nopass"

        var id: String { rawValue }

        /// Older app versions saved "WPA2" and "WEP". The web treats both as WPA.
        init(stored: String?) { self = stored.flatMap(Self.init(rawValue:)) ?? .wpa2 }
    }

    enum Problem: Error, Equatable {
        case nameMissing, nameTooLong, passwordMissing, passwordLength
    }

    var ssid = ""
    var password = ""
    var security = Security.wpa2
    var hidden = false
    var enabled = true

    init() {}

    init(_ action: PageConfigAction) {
        let metadata = action.metadata
        ssid = metadata?["ssid"]?.stringValue ?? ""
        password = metadata?["password"]?.stringValue ?? ""
        security = Security(stored: metadata?["security"]?.stringValue)
        hidden = metadata?["hidden"]?.boolValue ?? false
        enabled = action.isEnabled
    }

    /// What to show in the form, and what customers currently get. They differ when an older app
    /// version saved details that never reached customers; saving the form again fixes that.
    static func load(_ action: PageConfigAction, customers: SavedWifi?, isGuest: Bool) -> (form: WifiDetails, live: WifiDetails) {
        var form = WifiDetails(action)
        var live = form
        guard !isGuest else { return (form, live) }
        // A password in the page config was never stored where customers' phones read it.
        live.password = ""
        if let customers {
            live.ssid = customers.ssid
            live.security = Security(stored: customers.securityType)
            live.password = customers.password
        }
        if form.password.isEmpty, live.ssid == form.ssid, live.security == form.security { form.password = live.password }
        return (form, live)
    }

    /// What's wrong with the network details, if anything.
    var problem: Problem? {
        if ssid.trimmed.isEmpty { return .nameMissing }
        if ssid.trimmed.utf8.count > 32 { return .nameTooLong }
        guard security != .open else { return nil }
        if password.isEmpty { return .passwordMissing }
        // 64 characters is a raw hex key.
        return security == .wpa2 && !(8...64).contains(password.utf8.count) ? .passwordLength : nil
    }

    /// Like `problem`, but a blank password is fine while the saved network is unchanged.
    /// The server only updates the network customers join when a password comes with it.
    func problem(saving saved: WifiDetails?) -> Problem? {
        if problem == .passwordMissing, let saved, saved.ssid == ssid.trimmed, saved.security == security { return nil }
        return problem
    }

    /// Action metadata, keeping settings this app doesn't edit (such as `askEmail`).
    func metadata(updating current: JSONValue?) -> JSONValue {
        var values = current?.objectValue ?? [:]
        values["ssid"] = .string(ssid.trimmed)
        values["security"] = .string(security.rawValue)
        values["hidden"] = .bool(hidden)
        values["password"] = security == .open || password.isEmpty ? nil : .string(password)
        return .object(values)
    }
}

/// Body of `PUT /api/locations/:id`. Unlike `/api/tap/page-config` it encrypts the Wi-Fi
/// password and stores it where customers' phones read it. Actions left out are untouched.
struct WifiSave: Encodable {
    struct Action: Encodable {
        var id: String?
        var actionType = "wifi"
        var label: String?
        var sortOrder: Int?
        var isEnabled: Bool?
        var metadata: JSONValue?
        var delete: Bool?

        enum CodingKeys: String, CodingKey {
            case id, actionType, label, sortOrder, isEnabled, metadata, delete = "_delete"
        }
    }

    var actions: [Action]

    init(_ details: WifiDetails, replacing existing: PageConfigAction?, wasOpen: Bool, nextSortOrder: Int) {
        let metadata = details.metadata(updating: existing?.metadata)
        let new = Action(label: existing?.label ?? "Wi-Fi", sortOrder: existing?.sortOrder ?? nextSortOrder,
                         isEnabled: details.enabled, metadata: metadata)
        if let existing, details.security == .open, !wasOpen {
            // The server keeps the old network and password when an action becomes open;
            // only deleting the action clears them.
            actions = [Action(id: existing.id, delete: true), new]
        } else if let existing {
            actions = [Action(id: existing.id, isEnabled: details.enabled, metadata: metadata)]
        } else {
            actions = [new]
        }
    }
}

/// `GET /api/wifi-credentials`: the network customers are given.
struct SavedWifi: Decodable, Equatable {
    var ssid: String
    var securityType: String
    var password: String
}
