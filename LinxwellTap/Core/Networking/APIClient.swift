import Foundation
import Observation

/// Mobile API client — mirrors the React Native `apiClient()` pattern.
///
/// Headers sent on every request:
/// - `Authorization: Bearer <clerk-jwt>` when authenticated
/// - `x-guest-token: <token>` when guest (no Clerk JWT)
/// - `x-client-type: mobile` on POST/PUT/PATCH/DELETE (CSRF bypass)
/// - `Content-Type: application/json` on mutations with body
@Observable
final class APIClient: Sendable {
    private let session: SessionStore
    private let baseURL: URL
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    init(
        session: SessionStore,
        baseURL: URL = URL(string: Configuration.apiBaseURL)!
    ) {
        self.session = session
        self.baseURL = baseURL

        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        encoder.keyEncodingStrategy = .convertToSnakeCase
    }

    // MARK: - Public API

    /// GET request returning decoded JSON.
    func get<T: Decodable>(_ path: String) async throws -> T {
        try await request(path, method: .get)
    }

    /// POST request with optional body, returning decoded JSON.
    func post<T: Decodable>(_ path: String, body: (some Encodable)? = Optional<EmptyBody>.none) async throws -> T {
        try await request(path, method: .post, body: body)
    }

    /// PUT request with optional body, returning decoded JSON.
    func put<T: Decodable>(_ path: String, body: (some Encodable)? = Optional<EmptyBody>.none) async throws -> T {
        try await request(path, method: .put, body: body)
    }

    /// PATCH request with optional body, returning decoded JSON.
    func patch<T: Decodable>(_ path: String, body: (some Encodable)? = Optional<EmptyBody>.none) async throws -> T {
        try await request(path, method: .patch, body: body)
    }

    /// DELETE request returning decoded JSON.
    func delete<T: Decodable>(_ path: String) async throws -> T {
        try await request(path, method: .delete)
    }

    /// POST/PUT/PATCH/DELETE that returns no meaningful body.
    func send(_ path: String, method: HTTPMethod, body: (some Encodable)? = Optional<EmptyBody>.none) async throws {
        let _: EmptyResponse = try await request(path, method: method, body: body)
    }

    // MARK: - Core request

    private func request<T: Decodable>(
        _ path: String,
        method: HTTPMethod,
        body: (some Encodable)? = Optional<EmptyBody>.none
    ) async throws -> T {
        let url = baseURL.appendingPathComponent(path)
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = method.rawValue
        urlRequest.timeoutInterval = 15

        // Auth headers
        if let token = await session.clerkToken() {
            urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        } else if let guestToken = session.guestToken {
            urlRequest.setValue(guestToken, forHTTPHeaderField: "x-guest-token")
        }

        // CSRF bypass for mutations
        if method.isMutation {
            urlRequest.setValue("mobile", forHTTPHeaderField: "x-client-type")
        }

        // Body
        if method.isMutation, let body {
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            urlRequest.httpBody = try encoder.encode(body)
        }

        let (data, response) = try await URLSession.shared.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        guard httpResponse.statusCode >= 200, httpResponse.statusCode < 300 else {
            throw APIError.httpError(
                status: httpResponse.statusCode,
                path: path,
                body: String(data: data, encoding: .utf8)
            )
        }

        // Handle empty responses
        if data.isEmpty, T.self == EmptyResponse.self {
            return EmptyResponse() as! T
        }

        return try decoder.decode(T.self, from: data)
    }
}

// MARK: - Supporting types

enum HTTPMethod: String {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"

    var isMutation: Bool {
        self != .get
    }
}

struct EmptyBody: Encodable {}
struct EmptyResponse: Decodable {}

enum APIError: LocalizedError {
    case invalidResponse
    case httpError(status: Int, path: String, body: String?)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Invalid server response"
        case .httpError(let status, let path, let body):
            return body ?? "API error \(status) on \(path)"
        }
    }

    var statusCode: Int? {
        if case .httpError(let status, _, _) = self { return status }
        return nil
    }
}
