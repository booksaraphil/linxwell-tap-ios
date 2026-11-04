import Foundation

/// Guest session management — mirrors guest-session.ts.
///
/// Uses raw URLSession (not APIClient) because guest endpoints
/// don't require Clerk JWT auth (except /claim which needs both).
enum GuestSessionManager {

    // MARK: - Keychain operations

    static func getStoredToken() -> String? {
        KeychainManager.get(KeychainManager.guestTokenKey)
    }

    static func storeToken(_ token: String) {
        KeychainManager.set(KeychainManager.guestTokenKey, value: token)
    }

    static func clearToken() {
        KeychainManager.delete(KeychainManager.guestTokenKey)
        KeychainManager.delete(KeychainManager.guestOnboardedKey)
    }

    static func isOnboarded() -> Bool {
        KeychainManager.get(KeychainManager.guestOnboardedKey) == "1"
    }

    static func setOnboarded(_ complete: Bool) {
        if complete {
            KeychainManager.set(KeychainManager.guestOnboardedKey, value: "1")
        } else {
            KeychainManager.delete(KeychainManager.guestOnboardedKey)
        }
    }

    // MARK: - API calls

    /// Create a new guest workspace. Returns the raw token.
    static func createWorkspace() async throws -> String {
        let url = URL(string: "\(Configuration.apiBaseURL)\(APIRoutes.Guest.create)")!

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("mobile", forHTTPHeaderField: "x-client-type")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let body = String(data: data, encoding: .utf8) ?? "(no body)"
            throw GuestError.createFailed(body)
        }

        let result = try JSONDecoder().decode(CreateResponse.self, from: data)
        guard let token = result.token else {
            throw GuestError.noToken
        }

        return token
    }

    /// Retrieve guest workspace draft state.
    static func getSession(token: String) async throws -> GuestSessionData {
        let url = URL(string: "\(Configuration.apiBaseURL)\(APIRoutes.Guest.session)")!

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(token, forHTTPHeaderField: "x-guest-token")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw GuestError.sessionFetchFailed
        }

        return try JSONDecoder().decode(GuestSessionData.self, from: data)
    }

    /// Update guest workspace draft state.
    static func updateSession(token: String, update: GuestSessionUpdate) async throws {
        let url = URL(string: "\(Configuration.apiBaseURL)\(APIRoutes.Guest.session)")!

        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue(token, forHTTPHeaderField: "x-guest-token")
        request.setValue("mobile", forHTTPHeaderField: "x-client-type")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15
        request.httpBody = try JSONEncoder().encode(update)

        let (_, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw GuestError.sessionUpdateFailed
        }
    }

    /// Claim a guest workspace — requires BOTH Clerk JWT + guest token.
    static func claimWorkspace(token: String, clerkJwt: String) async throws -> String {
        let url = URL(string: "\(Configuration.apiBaseURL)\(APIRoutes.Guest.claim)")!

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(token, forHTTPHeaderField: "x-guest-token")
        request.setValue("mobile", forHTTPHeaderField: "x-client-type")
        request.setValue("Bearer \(clerkJwt)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw GuestError.claimFailed
        }

        let result = try JSONDecoder().decode(ClaimResponse.self, from: data)
        return result.locationId
    }
}

// MARK: - Types

struct GuestSessionData: Decodable {
    let id: String
    let draftExperience: [String: AnyCodable]?
    let draftBranding: [String: AnyCodable]?
    let step: String?
    let createdAt: String
    let expiresAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case draftExperience = "draft_experience"
        case draftBranding = "draft_branding"
        case step
        case createdAt = "created_at"
        case expiresAt = "expires_at"
    }
}

struct GuestSessionUpdate: Encodable {
    var draftExperience: [String: AnyCodable]?
    var draftBranding: [String: AnyCodable]?
    var step: String?

    enum CodingKeys: String, CodingKey {
        case draftExperience = "draft_experience"
        case draftBranding = "draft_branding"
        case step
    }
}

private struct CreateResponse: Decodable {
    let token: String?
}

private struct ClaimResponse: Decodable {
    let locationId: String

    enum CodingKeys: String, CodingKey {
        case locationId = "locationId"
    }
}

enum GuestError: LocalizedError {
    case createFailed(String)
    case noToken
    case sessionFetchFailed
    case sessionUpdateFailed
    case claimFailed

    var errorDescription: String? {
        switch self {
        case .createFailed(let body): return "Failed to create guest workspace: \(body)"
        case .noToken: return "Server did not return a guest token"
        case .sessionFetchFailed: return "Failed to fetch guest session"
        case .sessionUpdateFailed: return "Failed to update guest session"
        case .claimFailed: return "Failed to claim guest workspace"
        }
    }
}

/// Type-erased Codable wrapper for dynamic JSON dictionaries.
struct AnyCodable: Codable {
    let value: Any

    init(_ value: Any) { self.value = value }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) { value = string }
        else if let int = try? container.decode(Int.self) { value = int }
        else if let double = try? container.decode(Double.self) { value = double }
        else if let bool = try? container.decode(Bool.self) { value = bool }
        else if container.decodeNil() { value = NSNull() }
        else { value = String(describing: try container.decode([String: AnyCodable].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch value {
        case let string as String: try container.encode(string)
        case let int as Int: try container.encode(int)
        case let double as Double: try container.encode(double)
        case let bool as Bool: try container.encode(bool)
        case is NSNull: try container.encodeNil()
        default: try container.encodeNil()
        }
    }
}
