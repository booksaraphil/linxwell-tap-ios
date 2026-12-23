import NetworkExtension
import Observation

/// Joins the owner's network from this phone to check the details customers will use.
@Observable
@MainActor
final class WifiTester {
    enum Outcome: Equatable {
        case success
        /// Already on this network, so iOS doesn't check the password.
        case alreadyConnected
        case notJoined
        case wrongPasswordFormat
        case unavailable
    }

    enum State: Equatable {
        case idle, joining, checking
        case finished(Outcome)
    }

    private(set) var state = State.idle

    var isRunning: Bool { state == .joining || state == .checking }

    /// Clears the result once the details it was for have changed.
    func reset() {
        if !isRunning { state = .idle }
    }

    func test(_ details: WifiDetails) async {
        guard !isRunning else { return }
        state = .joining
        let ssid = details.ssid.trimmed
        let configuration = details.security == .open
            ? NEHotspotConfiguration(ssid: ssid)
            : NEHotspotConfiguration(ssid: ssid, passphrase: details.password, isWEP: false)
        configuration.hidden = details.hidden
        do {
            try await NEHotspotConfigurationManager.shared.apply(configuration)
        } catch {
            state = Self.state(after: error)
            return
        }
        // iOS also reports success when the join fails, so look at the network itself.
        state = .checking
        if await staysConnected(to: ssid) {
            state = .finished(.success)
        } else {
            // Don't leave wrong details saved on the owner's phone.
            NEHotspotConfigurationManager.shared.removeConfiguration(forSSID: ssid)
            state = .finished(.notJoined)
        }
    }

    nonisolated static func state(after error: Error) -> State {
        let error = error as NSError
        guard error.domain == NEHotspotConfigurationErrorDomain,
              let code = NEHotspotConfigurationError(rawValue: error.code) else { return .finished(.unavailable) }
        switch code {
        case .userDenied: return .idle
        case .alreadyAssociated: return .finished(.alreadyConnected)
        case .invalidWPAPassphrase: return .finished(.wrongPasswordFormat)
        default: return .finished(.unavailable)
        }
    }

    /// Waits up to 10 seconds for the network, then checks it holds.
    private func staysConnected(to ssid: String) async -> Bool {
        for _ in 0..<10 {
            if await NEHotspotNetwork.fetchCurrent()?.ssid == ssid {
                try? await Task.sleep(for: .seconds(2))
                return await NEHotspotNetwork.fetchCurrent()?.ssid == ssid
            }
            try? await Task.sleep(for: .seconds(1))
        }
        return false
    }
}
