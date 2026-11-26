import Foundation

struct WifiCredentials: Decodable {
    let ssid: String
    let securityType: String
    let password: String
    let qrPayload: String
    let actionId: String
    let askEmail: Bool
}

func fetchWifiCredentials(publicId: String) async throws -> WifiCredentials {
    guard let url = URL(string: "\(Configuration.apiBaseURL)/api/wifi-credentials?pid=\(publicId)") else {
        throw URLError(.badURL)
    }
    let (data, response) = try await URLSession.shared.data(from: url)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
        throw URLError(.badServerResponse)
    }
    return try JSONDecoder().decode(WifiCredentials.self, from: data)
}
