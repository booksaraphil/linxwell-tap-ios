import Foundation
import Testing
@testable import LinxwellTapApp

/// Answers requests to `gallery.test` inside the app, so nothing reaches a network.
private final class StubServer: URLProtocol {
    struct Seen { let request: URLRequest; let body: Data }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen: [Seen] = []
    nonisolated(unsafe) private static var answer: (status: Int, json: String) = (200, "{}")

    static func reset(status: Int = 200, _ json: String = "{}") {
        lock.withLock { seen = []; answer = (status, json) }
    }
    /// Requests other than the CSRF token's.
    static var requests: [Seen] { lock.withLock { seen } }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "gallery.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        var reply = (status: 200, json: #"{"token":"csrf"}"#)
        if url.path != "/api/csrf-token" {
            let body = Self.body(of: request)
            reply = Self.lock.withLock {
                Self.seen.append(Seen(request: request, body: body))
                return Self.answer
            }
        }
        let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(buffer, count: count) }
        return data
    }
}

/// The real APIClient and backend against the stub. One at a time: they share it.
@MainActor
@Suite(.serialized)
final class GalleryRequestTests {
    private let backend: LiveGalleryBackend

    init() {
        URLProtocol.registerClass(StubServer.self)
        let session = SessionStore()
        session.setClerkTokenProvider { _ in "jwt" }
        session.setSession(tenantId: "tenant", role: .owner, onboardingComplete: true)
        backend = LiveGalleryBackend(api: APIClient(session: session, baseURL: "https://gallery.test"))
    }

    deinit { URLProtocol.unregisterClass(StubServer.self) }

    private func only() throws -> (method: String?, target: String, body: Data, request: URLRequest) {
        #expect(StubServer.requests.count == 1)
        let seen = try #require(StubServer.requests.first)
        let url = try #require(seen.request.url)
        return (seen.request.httpMethod, url.path + (url.query.map { "?\($0)" } ?? ""), seen.body, seen.request)
    }

    private func json(_ data: Data) throws -> NSDictionary {
        try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    @Test func listAndSignIn() async throws {
        StubServer.reset(#"{"photos":[],"counts":{}}"#)
        _ = try await backend.page(locationId: "a&b", tab: .live)
        let sent = try only()
        #expect(sent.method == "GET")
        #expect(sent.request.url?.absoluteString == "https://gallery.test/api/gallery?locationId=a%26b&tab=live")
        #expect(sent.request.value(forHTTPHeaderField: "Authorization") == "Bearer jwt")
    }

    @Test(arguments: [GalleryAction.approve, .reject, .hide, .first])
    func actions(action: GalleryAction) async throws {
        StubServer.reset()
        try await backend.perform(action, photoId: "p", locationId: "loc")
        let sent = try only()
        #expect(sent.method == "PATCH")
        #expect(sent.target == "/api/gallery/p")
        #expect(try json(sent.body) == ["locationId": "loc", "action": action.rawValue])
    }

    @Test func delete() async throws {
        StubServer.reset()
        try await backend.perform(.delete, photoId: "p", locationId: "loc")
        let sent = try only()
        #expect(sent.method == "DELETE")
        #expect(sent.target == "/api/gallery/p?locationId=loc")
    }

    /// The server refuses a body without `itemId`, so unlinking must send `null`.
    @Test func linkAndUnlinkService() async throws {
        StubServer.reset()
        try await backend.setItem("svc", photoId: "p", locationId: "loc")
        #expect(try json(only().body) == ["locationId": "loc", "action": "item", "itemId": "svc"])
        StubServer.reset()
        try await backend.setItem(nil, photoId: "p", locationId: "loc")
        #expect(try json(only().body) == ["locationId": "loc", "action": "item", "itemId": NSNull()])
    }

    @Test(arguments: GallerySwitch.allCases)
    func onlyTheChangedSwitchIsSent(key: GallerySwitch) async throws {
        StubServer.reset(#"{"settings":{"enabled":false,"clientUploadsEnabled":false,"autoApprove":false}}"#)
        let saved = try await backend.change(key, to: false, locationId: "loc")
        let sent = try only()
        #expect(sent.method == "PATCH")
        #expect(sent.target == "/api/gallery/settings")
        #expect(try json(sent.body) == ["locationId": "loc", key.rawValue: false])
        #expect(!saved[key])
    }

    @Test func uploadSendsTheFormTheServerReads() async throws {
        StubServer.reset(status: 201, #"{"id":"n","live":true,"warnings":["dark"]}"#)
        let fields = GalleryRules.uploadFields(locationId: "loc", consent: true, social: true, itemId: "svc")
        let reply = try await backend.upload(Data("PHOTO".utf8), fields: fields)
        #expect(reply.live == true)
        #expect(reply.warnings == ["dark"])
        let sent = try only()
        #expect(sent.method == "POST")
        #expect(sent.target == "/api/gallery")
        #expect(sent.request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)
        let form = String(decoding: sent.body, as: UTF8.self)
        for (name, value) in ["locationId": "loc", "consent": "yes", "social": "yes", "itemId": "svc"] {
            #expect(form.contains("name=\"\(name)\"\r\n\r\n\(value)\r\n"))
        }
        #expect(form.contains("name=\"file\"; filename=\"photo.jpg\"\r\nContent-Type: image/jpeg\r\n\r\nPHOTO\r\n"))
    }

    @Test func untickedBoxesAreNotSent() {
        #expect(GalleryRules.uploadFields(locationId: "loc", consent: false, social: false, itemId: nil) == ["locationId": "loc"])
    }

    @Test func refusalCarriesTheServersCode() async {
        StubServer.reset(status: 402, #"{"error":"tap_not_live"}"#)
        do {
            try await backend.perform(.approve, photoId: "p", locationId: "loc")
            Issue.record("Expected a refusal")
        } catch {
            #expect(GalleryRules.errorCode(error) == "tap_not_live")
        }
    }

    // MARK: Answers

    @Test func fullAnswer() async throws {
        StubServer.reset(#"""
        {"photos":[{"id":"p","source":"client","status":"approved","width":1500,"height":2000,"url":"u","thumbUrl":"t",
        "itemId":"s","itemName":"Gel","creditHandle":"maya","socialAllowed":true,"likes":3,"autoApproved":true,
        "check":{"result":"clear","reasons":[]},"createdAt":"2026-12-22T10:00:00.123456+00:00","addedLater":{"x":1}}],
        "counts":{"waiting":1,"live":2,"hidden":3,"addedLater":4},
        "settings":{"enabled":true,"clientUploadsEnabled":false,"autoApprove":true},
        "items":[{"id":"s","name":"Gel"}],"role":"owner","minLive":6,"addedLater":true}
        """#)
        let page = try await backend.page(locationId: "loc", tab: .live)
        let photo = try #require(page.photos.first)
        #expect(photo.thumbUrl == "t")
        #expect(photo.creditHandle == "maya")
        #expect(photo.autoApproved == true)
        #expect(photo.aspectRatio == 0.75)
        #expect(GalleryTab.allCases.map { page.counts[$0] } == [1, 2, 3])
        #expect(page.isOwner)
        #expect(page.minLive == 6)
        #expect(Formatting.date(from: photo.createdAt) != nil)
    }

    @Test func bareAnswer() async throws {
        StubServer.reset(#"{"photos":[{"id":"p","check":null}],"counts":{}}"#)
        let page = try await backend.page(locationId: "loc", tab: .waiting)
        #expect(page.photos.first?.check == nil)
        #expect(page.counts[.waiting] == 0)
        #expect(!page.isOwner)
    }

    @Test func places() async throws {
        StubServer.reset(#"{"places":[{"locationId":"1","name":"High St","businessName":null,"role":"manager"},{"locationId":"2","name":"A","businessName":"B","role":"owner"}]}"#)
        let places = try await backend.places()
        #expect(places.map(\.title) == ["High St", "A"])
        #expect(places.map(\.subtitle) == [nil, "B"])
    }
}
