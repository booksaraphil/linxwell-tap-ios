import Foundation
import Observation
import os

/// Mobile API client — mirrors the React Native `apiClient()` pattern.
///
/// Headers sent on every request:
/// - `Authorization: Bearer <clerk-jwt>` when authenticated
/// - `x-guest-token: <token>` when guest (no Clerk JWT)
/// - `x-client-type: mobile` on POST/PUT/PATCH/DELETE
/// - `x-csrf-token` + matching `csrf-token` cookie on POST/PUT/PATCH/DELETE — the web
///   middleware's double-submit CSRF check has no mobile bypass, so mutations to
///   non-exempt routes (e.g. `/api/shop/checkout`) are rejected with 403 without it
/// - `Content-Type: application/json` on mutations with body
///
/// Decoding: responses mix snake_case and camelCase keys, so the default
/// decoder uses `.convertFromSnakeCase` and models declare camelCase
/// properties (which match both forms). Use `getRaw`/`requestRaw` when the
/// payload contains free-form JSON whose keys must be preserved verbatim.
///
/// Encoding: request bodies are sent exactly as declared — the backend
/// expects camelCase bodies (matching the RN hooks).
@Observable
final class APIClient {
    let session: SessionStore
    private let baseURL: String

    @ObservationIgnored private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()
    @ObservationIgnored private let rawDecoder = JSONDecoder()
    @ObservationIgnored private let encoder = JSONEncoder()
    /// Cached CSRF token from `/api/csrf-token` (server cookie lives 24h).
    @ObservationIgnored private var csrfToken: String?
    @ObservationIgnored private var locationRequest: (generation: Int, task: Task<Void, Error>)?

    init(session: SessionStore, baseURL: String = Configuration.apiBaseURL) {
        self.session = session
        self.baseURL = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
    }

    // MARK: - Public API

    /// GET request returning decoded JSON.
    func get<T: Decodable>(_ path: String) async throws -> T {
        try await decode(await perform(path, method: .get, body: nil), path: path, raw: false)
    }

    /// GET request decoded without key conversion (for free-form JSON payloads).
    func getRaw<T: Decodable>(_ path: String) async throws -> T {
        try await decode(await perform(path, method: .get, body: nil), path: path, raw: true)
    }

    func post<T: Decodable>(_ path: String, body: (some Encodable)? = Optional<EmptyBody>.none) async throws -> T {
        try await decode(await perform(path, method: .post, body: try encode(body)), path: path, raw: false)
    }

    func put<T: Decodable>(_ path: String, body: (some Encodable)? = Optional<EmptyBody>.none) async throws -> T {
        try await decode(await perform(path, method: .put, body: try encode(body)), path: path, raw: false)
    }

    func patch<T: Decodable>(_ path: String, body: (some Encodable)? = Optional<EmptyBody>.none) async throws -> T {
        try await decode(await perform(path, method: .patch, body: try encode(body)), path: path, raw: false)
    }

    func delete<T: Decodable>(_ path: String) async throws -> T {
        try await decode(await perform(path, method: .delete, body: nil), path: path, raw: false)
    }

    /// Mutation that ignores the response body.
    func send(_ path: String, method: HTTPMethod, body: (some Encodable)? = Optional<EmptyBody>.none) async throws {
        _ = try await perform(path, method: method, body: try encode(body))
    }

    /// Multipart upload of a single file field (used for logo / cover / photo uploads).
    func upload<T: Decodable>(
        _ path: String,
        fileData: Data,
        fileName: String,
        mimeType: String,
        fieldName: String = "file",
        fields: [String: String] = [:]
    ) async throws -> T {
        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()
        for (key, value) in fields {
            body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(value)\r\n")
        }
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(fieldName)\"; filename=\"\(fileName)\"\r\n")
        body.append("Content-Type: \(mimeType)\r\n\r\n")
        body.append(fileData)
        body.append("\r\n--\(boundary)--\r\n")

        let data = try await perform(
            path,
            method: .post,
            body: body,
            contentType: "multipart/form-data; boundary=\(boundary)",
            timeout: 60
        )
        return try decode(data, path: path, raw: false)
    }

    // MARK: - Core request

    private func encode(_ body: (some Encodable)?) throws -> Data? {
        guard let body else { return nil }
        return try encoder.encode(body)
    }

    private func perform(
        _ path: String,
        method: HTTPMethod,
        body: Data?,
        contentType: String = "application/json",
        timeout: TimeInterval = 15,
        isCSRFRetry: Bool = false
    ) async throws -> Data {
        // String concatenation (not appendingPathComponent) so `?query` survives.
        let locationId = try await locationId(for: path)
        guard let url = URL(string: baseURL + Self.scopedToLocation(path, locationId: locationId)) else {
            throw APIError.invalidURL(path)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.timeoutInterval = timeout

        if let token = await session.clerkToken() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        } else if let guestToken = session.guestToken {
            request.setValue(guestToken, forHTTPHeaderField: "x-guest-token")
        }

        if method.isMutation {
            request.setValue("mobile", forHTTPHeaderField: "x-client-type")
            if let body {
                request.setValue(contentType, forHTTPHeaderField: "Content-Type")
                request.httpBody = body
            }
            // Double-submit: send the token as both header and cookie. Cookies are set
            // explicitly (not via the shared cookie store) so the pair always matches.
            let token = try await currentCSRFToken()
            request.httpShouldHandleCookies = false
            request.setValue(token, forHTTPHeaderField: "x-csrf-token")
            request.setValue("csrf-token=\(token)", forHTTPHeaderField: "Cookie")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }
        // A rejected token (e.g. expired) gets one retry with a fresh one.
        if method.isMutation, !isCSRFRetry, http.statusCode == 403,
           Self.errorMessage(from: data) == "Invalid CSRF token" {
            csrfToken = nil
            return try await perform(path, method: method, body: body, contentType: contentType,
                                     timeout: timeout, isCSRFRetry: true)
        }
        guard (200..<300).contains(http.statusCode) else {
            #if DEBUG
            Logger(subsystem: "com.linxwell.tap", category: "API").error(
                "\(method.rawValue, privacy: .public) \(path, privacy: .public) → \(http.statusCode) auth=\(request.value(forHTTPHeaderField: "Authorization") != nil) guest=\(request.value(forHTTPHeaderField: "x-guest-token") != nil) body=\(String(decoding: data.prefix(300), as: UTF8.self), privacy: .public)"
            )
            #endif
            throw APIError.httpError(status: http.statusCode, path: path, message: Self.errorMessage(from: data), body: data)
        }
        return data
    }

    private func decode<T: Decodable>(_ data: Data, path: String, raw: Bool) throws -> T {
        if T.self == EmptyResponse.self {
            return EmptyResponse() as! T
        }
        do {
            return try (raw ? rawDecoder : decoder).decode(T.self, from: data)
        } catch {
            #if DEBUG
            print("[APIClient] Decode failed for \(path): \(error)")
            #endif
            throw APIError.decoding(path: path, underlying: error)
        }
    }

    private struct CSRFTokenResponse: Decodable { let token: String }

    /// Returns the cached CSRF token, fetching one from `/api/csrf-token` if needed.
    private func currentCSRFToken() async throws -> String {
        if let csrfToken { return csrfToken }
        guard let url = URL(string: baseURL + "/api/csrf-token") else {
            throw APIError.invalidURL("/api/csrf-token")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        // Don't send a stale cookie: the server would echo that value back instead
        // of minting a new one, and we want the response token to be authoritative.
        request.httpShouldHandleCookies = false
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw APIError.invalidResponse
        }
        let token = try rawDecoder.decode(CSRFTokenResponse.self, from: data).token
        csrfToken = token
        return token
    }

    /// Adds the current location to endpoints that belong to one, here once rather than in every
    /// call; an explicit `locationId` wins. Loyalty rejects requests without it. The others would
    /// answer for the primary location or the whole account instead. Loyalty saves also need it
    /// in the body: see `LocationScoped`.
    static func scopedToLocation(_ path: String, locationId: String?) -> String {
        guard needsLocation(path), let locationId else { return path }
        let separator = path.contains("?") ? "&" : "?"
        return "\(path)\(separator)locationId=\(locationId.queryEncoded)"
    }

    private static let locationLists: Set<String> = [
        APIRoutes.PageConfig.config, APIRoutes.Feedback.list, APIRoutes.Devices.list,
    ]

    private static func isLoyalty(_ path: String) -> Bool { path.hasPrefix("/api/loyalty/") }

    private static func needsLocation(_ path: String) -> Bool {
        let endpoint = String(path.prefix { $0 != "?" })
        return (isLoyalty(path) || locationLists.contains(endpoint)) && !path.contains("locationId=")
    }

    private func locationId(for path: String) async throws -> String? {
        guard Self.needsLocation(path) else { return nil }
        do {
            return try await currentLocationId()
        } catch APIError.noLocation where !Self.isLoyalty(path) {
            return nil // a new account: page-config creates its first location
        }
    }

    /// The current location's id, fetched once and then kept up to date by `fetchLocations`
    /// and `SessionStore.selectLocation`. Screens loading together share one request.
    @MainActor
    func currentLocationId() async throws -> String {
        if let id = session.currentLocationId { return id }
        let request: Task<Void, Error>
        if let pending = locationRequest, pending.generation == session.generation {
            request = pending.task
        } else {
            request = Task { _ = try await fetchLocations() }
            locationRequest = (session.generation, request)
        }
        defer { if locationRequest?.task == request { locationRequest = nil } }
        try await request.value
        guard let id = session.currentLocationId else { throw APIError.noLocation }
        return id
    }

    /// Mirrors RN `ApiError`: prefer the `{ error: string }` field from the body, unless it is
    /// a code such as `already_today` and the body also has a readable `message`.
    static func errorMessage(from data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let message = (object["message"] as? String)?.nilIfBlank
        guard let error = object["error"] as? String else { return message }
        let isCode = error.range(of: "^[a-z]+(_[a-z]+)*$", options: .regularExpression) != nil
        return isCode ? message ?? error : error
    }
}

// MARK: - Supporting types

enum HTTPMethod: String {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"

    var isMutation: Bool { self != .get }
}

struct EmptyBody: Encodable {}
struct EmptyResponse: Decodable {}

/// Adds `locationId` to a body. Loyalty saves read it from the body only, not the query.
struct LocationScoped<Body: Encodable>: Encodable {
    let locationId: String
    let body: Body

    private enum CodingKeys: String, CodingKey { case locationId }

    func encode(to encoder: Encoder) throws {
        try body.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(locationId, forKey: .locationId)
    }
}

enum APIError: LocalizedError {
    case invalidURL(String)
    case invalidResponse
    /// The account has no location yet, so there is nothing to load loyalty for.
    case noLocation
    case httpError(status: Int, path: String, message: String?, body: Data)
    case decoding(path: String, underlying: Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let path):
            return "Invalid URL: \(path)"
        case .invalidResponse:
            return "Invalid server response"
        case .noLocation:
            return t("tapMobile.locations.emptyBody")
        case .httpError(let status, let path, let message, _):
            return message ?? "API error \(status) on \(path)"
        case .decoding:
            return t("mobile.common.error")
        }
    }

    var statusCode: Int? {
        if case .httpError(let status, _, _, _) = self { return status }
        return nil
    }

    /// What the server said with a refusal, such as when the last stamp was.
    func details<T: Decodable>(_ type: T.Type) -> T? {
        guard case .httpError(_, _, _, let body) = self else { return nil }
        return try? JSONDecoder().decode(type, from: body)
    }
}

private extension Data {
    mutating func append(_ string: String) {
        append(Data(string.utf8))
    }
}
