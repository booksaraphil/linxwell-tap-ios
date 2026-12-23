import Foundation
import NetworkExtension
import Testing
@testable import LinxwellTapApp

struct WifiDetailsTests {
    private func details(_ ssid: String = "Salon", _ password: String = "kairo123",
                         _ security: WifiDetails.Security = .wpa2) -> WifiDetails {
        var details = WifiDetails()
        details.ssid = ssid
        details.password = password
        details.security = security
        return details
    }

    private func action(security: String = "WPA") -> PageConfigAction {
        PageConfigAction(id: "a1", actionType: "wifi", label: "Free Wi-Fi", url: nil, sortOrder: 4, isEnabled: true, icon: nil,
                         metadata: ["ssid": "Salon", "security": .string(security), "askEmail": false])
    }

    private func sent(_ save: WifiSave) throws -> [[String: Any]] {
        let body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(save)) as? [String: Any]
        return try #require(body?["actions"] as? [[String: Any]])
    }

    @Test func onlyServerSecurityTypesAreUsed() {
        #expect(WifiDetails(action(security: "WPA2")).security.rawValue == "WPA")
        #expect(WifiDetails(action(security: "WEP")).security.rawValue == "WPA")
        #expect(WifiDetails(action(security: "WPA3")).security == .wpa3)
        #expect(WifiDetails(action(security: "nopass")).security == .open)
    }

    @Test func problemsAreFound() {
        #expect(details().problem == nil)
        #expect(details(" ").problem == .nameMissing)
        #expect(details(String(repeating: "é", count: 17)).problem == .nameTooLong) // 34 bytes
        #expect(details("Salon", "").problem == .passwordMissing)
        #expect(details("Salon", "short").problem == .passwordLength)
        #expect(details("Salon", "short", .wpa3).problem == nil)
        #expect(details("Salon", "", .open).problem == nil)
    }

    @Test func blankPasswordIsKeptOnlyForTheSameNetwork() {
        let saved = details("Salon", "")
        #expect(details("Salon", "").problem(saving: saved) == nil)
        #expect(details("Other", "").problem(saving: saved) == .passwordMissing)
        #expect(details("Salon", "", .wpa3).problem(saving: saved) == .passwordMissing)
        #expect(details("Salon", "").problem(saving: nil) == .passwordMissing)
    }

    @Test func savedPasswordIsShown() {
        let loaded = WifiDetails.load(action(), customers: SavedWifi(ssid: "Salon", securityType: "WPA", password: "kairo123"), isGuest: false)
        #expect(loaded.form.password == "kairo123")
        #expect(loaded.form == loaded.live) // nothing to save
    }

    @Test func detailsThatNeverReachedCustomersCanBeSavedAgain() {
        var old = action(security: "WPA2")
        old.metadata?["password"] = "newpass123"
        let customers = SavedWifi(ssid: "Old network", securityType: "WPA", password: "oldpass123")
        let loaded = WifiDetails.load(old, customers: customers, isGuest: false)
        #expect(loaded.form.ssid == "Salon")
        #expect(loaded.form.password == "newpass123")
        #expect(loaded.form != loaded.live)

        let renamed = WifiDetails.load(action(), customers: customers, isGuest: false)
        #expect(renamed.form.password.isEmpty) // the old network's password isn't offered
        #expect(renamed.form.problem(saving: renamed.live) == .passwordMissing)

        let guest = WifiDetails.load(old, customers: nil, isGuest: true)
        #expect(guest.form == guest.live)
    }

    @Test func updateSendsPasswordAndKeepsOtherSettings() throws {
        let actions = try sent(WifiSave(details(), replacing: action(), wasOpen: false, nextSortOrder: 9))
        #expect(actions.count == 1)
        #expect(actions[0]["id"] as? String == "a1")
        #expect(actions[0]["_delete"] == nil)
        let metadata = try #require(actions[0]["metadata"] as? [String: Any])
        #expect(metadata["password"] as? String == "kairo123")
        #expect(metadata["security"] as? String == "WPA")
        #expect(metadata["askEmail"] as? Bool == false)
    }

    @Test func newNetworkGoesLast() throws {
        let actions = try sent(WifiSave(details(), replacing: nil, wasOpen: false, nextSortOrder: 9))
        #expect(actions.count == 1)
        #expect(actions[0]["id"] == nil)
        #expect(actions[0]["sortOrder"] as? Int == 9)
    }

    @Test func goingOpenReplacesTheActionToClearTheOldPassword() throws {
        let open = details("Salon", "kairo123", .open)
        let actions = try sent(WifiSave(open, replacing: action(), wasOpen: false, nextSortOrder: 9))
        #expect(actions.count == 2)
        #expect(actions[0]["_delete"] as? Bool == true)
        #expect(actions[0]["id"] as? String == "a1")
        #expect(actions[1]["id"] == nil)
        #expect(actions[1]["label"] as? String == "Free Wi-Fi")
        #expect(actions[1]["sortOrder"] as? Int == 4)
        #expect((actions[1]["metadata"] as? [String: Any])?["password"] == nil)
        #expect(try sent(WifiSave(open, replacing: action(security: "nopass"), wasOpen: true, nextSortOrder: 9)).count == 1)
    }

    @Test func joinErrorsBecomeResults() {
        func state(_ code: NEHotspotConfigurationError) -> WifiTester.State {
            WifiTester.state(after: NSError(domain: NEHotspotConfigurationErrorDomain, code: code.rawValue))
        }
        #expect(state(.userDenied) == .idle)
        #expect(state(.alreadyAssociated) == .finished(.alreadyConnected))
        #expect(state(.invalidWPAPassphrase) == .finished(.wrongPasswordFormat))
        #expect(state(.internal) == .finished(.unavailable))
        #expect(WifiTester.state(after: URLError(.timedOut)) == .finished(.unavailable))
    }
}
