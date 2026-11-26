import NetworkExtension

@Observable
final class WifiService {
    enum State: Equatable {
        case idle
        case connecting
        case connected
        case failed(String)
    }

    private(set) var state: State = .idle

    func connect(ssid: String, security: String, password: String) async {
        state = .connecting

        let config: NEHotspotConfiguration

        switch security.lowercased() {
        case "nopass":
            config = NEHotspotConfiguration(ssid: ssid)
        case "wep":
            config = NEHotspotConfiguration(ssid: ssid, passphrase: password, isWEP: true)
        default: // WPA, WPA2, WPA3
            config = NEHotspotConfiguration(ssid: ssid, passphrase: password, isWEP: false)
        }

        config.joinOnce = false // persist the network

        do {
            try await NEHotspotConfigurationManager.shared.apply(config)
            state = .connected
        } catch let error as NSError {
            // NEHotspotConfigurationError.alreadyAssociated = 13
            if error.domain == NEHotspotConfigurationErrorDomain && error.code == 13 {
                state = .connected
            } else if error.domain == NEHotspotConfigurationErrorDomain && error.code == 7 {
                // User cancelled the system dialog
                state = .idle
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }
}
