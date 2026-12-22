import Foundation
import Testing
@testable import LinxwellTapApp

/// Answers requests to `loyalty.test` inside the app, so nothing reaches a network.
private final class LoyaltyStub: URLProtocol {
    struct Seen { let method: String; let path: String; let query: String?; let body: NSDictionary? }
    typealias Reply = (status: Int, json: String)
    private static let lock = NSLock()
    nonisolated(unsafe) private static var log: [Seen] = []
    nonisolated(unsafe) private static var answer: (Seen) -> Reply = { _ in (200, "{}") }

    static func reset(_ answer: @escaping (Seen) -> Reply) { lock.withLock { log = []; self.answer = answer } }
    static var seen: [Seen] { lock.withLock { log } }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "loyalty.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        var reply: Reply = (200, #"{"token":"csrf"}"#)
        if url.path != "/api/csrf-token" {
            let seen = Seen(method: request.httpMethod ?? "", path: url.path, query: url.query,
                            body: try? JSONSerialization.jsonObject(with: Self.body(of: request)) as? NSDictionary)
            let answer = Self.lock.withLock { Self.log.append(seen); return Self.answer }
            reply = answer(seen)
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
        var buffer = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(buffer, count: count) }
        return data
    }
}

/// The real APIClient against the stub. One at a time: they share it and the Keychain.
@MainActor
@Suite(.serialized)
final class LoyaltyRequestTests {
    private let session = SessionStore()
    private let api: APIClient
    private static let locations = #"{"locations":[{"id":"loc-1","name":"One","isPrimary":false},{"id":"loc-2","name":"Two","isPrimary":true}]}"#

    init() {
        URLProtocol.registerClass(LoyaltyStub.self)
        session.setClerkTokenProvider { _ in "jwt" }
        session.setSession(userId: "user-1", tenantId: "tenant", role: .owner, onboardingComplete: true)
        api = APIClient(session: session, baseURL: "https://loyalty.test")
        Self.clearScanner()
        reply { _ in (200, "{}") }
    }

    deinit {
        URLProtocol.unregisterClass(LoyaltyStub.self)
        Self.clearScanner()
    }

    nonisolated private static func clearScanner() {
        KeychainManager.delete(KeychainManager.scannerDeviceTokenKey)
        KeychainManager.delete(KeychainManager.scannerDeviceUserKey)
    }

    /// `/api/locations` always answers with the two locations; the rest is up to the test.
    private func reply(_ answer: @escaping (LoyaltyStub.Seen) -> LoyaltyStub.Reply) {
        LoyaltyStub.reset { $0.path == "/api/locations" ? (200, Self.locations) : answer($0) }
    }

    private var sent: [LoyaltyStub.Seen] { LoyaltyStub.seen.filter { $0.path != "/api/locations" } }

    // MARK: Location

    @Test func readsUseThePrimaryLocationNotTheTenant() async throws {
        reply { _ in (200, #"{"programme":null}"#) }
        _ = try await api.loyaltyProgramme()
        _ = try await api.loyaltyProgramme()
        #expect(sent.map(\.query) == ["locationId=loc-2", "locationId=loc-2"])
        #expect(LoyaltyStub.seen.count == 3) // locations fetched once
    }

    @Test func everySaveHasTheLocationInItsBody() async throws {
        reply { $0.path.hasSuffix("/stamp") ? (200, #"{"visitCount":3}"#) : (200, #"{"automations":[]}"#) }
        try await api.saveLoyaltyProgramme(ProgrammeSaveBody(nil, isActive: true))
        try await api.saveLoyaltySegments(LoyaltySegments())
        try await api.createCampaign(CreateCampaignBody(segment: "all", rewardText: "Tea", subjectLine: nil, timing: "now",
                                                        validDays: 30, remindBeforeExpiry: true))
        try await api.toggleAutomation(.welcome, isEnabled: true)
        #expect(try await api.stampCustomer("c1") == 3)

        let saves = sent.filter { $0.method != "GET" }
        #expect(saves.map(\.path) == ["/api/loyalty/programme", "/api/loyalty/segments", "/api/loyalty/campaigns",
                                      "/api/loyalty/automations", "/api/loyalty/customers/c1/stamp"])
        for save in saves { #expect(save.body?["locationId"] as? String == "loc-2", "\(save.path)") }
        #expect(saves[2].body?["rewardText"] as? String == "Tea") // the rest of the body survives
    }

    @Test func switchingLocationMovesLoyaltyAndResetsItsScreens() async throws {
        reply { _ in (200, #"{"programme":null}"#) }
        _ = try await api.loyaltyProgramme()
        let revision = session.locationRevision
        try await api.switchLocation("loc-1")
        _ = try await api.loyaltyProgramme()
        #expect(sent.last?.query == "locationId=loc-1")
        #expect(session.locationRevision == revision + 1)
    }

    @Test func failedSwitchKeepsTheLocation() async throws {
        _ = try await api.fetchLocations()
        reply { _ in (500, "{}") }
        await #expect(throws: APIError.self) { try await api.switchLocation("loc-1") }
        #expect(session.currentLocationId == "loc-2")
    }

    @Test func signingOutOrChangingUserForgetsTheLocation() async throws {
        _ = try await api.fetchLocations()
        session.setSession(userId: "user-2", tenantId: "tenant", role: .owner, onboardingComplete: true)
        #expect(session.currentLocationId == nil)
        _ = try await api.fetchLocations()
        session.clearSession()
        #expect(session.currentLocationId == nil)
    }

    @Test func noLocationSendsNothing() async {
        LoyaltyStub.reset { _ in (200, #"{"locations":[]}"#) }
        await #expect(throws: APIError.self) { _ = try await api.loyaltyProgramme() }
        #expect(sent.isEmpty)
    }

    // MARK: Nothing saved is lost

    @Test func togglingAnAutomationKeepsItsSettings() async throws {
        reply { _ in (200, #"{"automations":[{"id":"a","automation_type":"birthday","is_enabled":false,"timing_hours":7,"valid_days":21,"subject_line":"Hi","reward_text":"Cake"}]}"#) }
        try await api.toggleAutomation(.birthday, isEnabled: true)
        #expect(sent.last?.body == ["locationId": "loc-2", "automationType": "birthday", "isEnabled": true,
                                    "timingHours": 7, "validDays": 21, "subjectLine": "Hi", "rewardText": "Cake"])
    }

    @Test func toggleSavesNothingWhenSettingsCannotBeRead() async {
        reply { _ in (500, "{}") }
        await #expect(throws: APIError.self) { try await api.toggleAutomation(.birthday, isEnabled: true) }
        #expect(!sent.contains { $0.method == "PUT" })
    }

    private static let discount = LoyaltyProgramme(
        id: "p", name: "Card", description: "About", isActive: true, autoEarnEnabled: false,
        reward: LoyaltyReward(rewardType: "FIXED_DISCOUNT", rewardValue: 500, visitsRequired: 8, rewardName: "£5.00 off", minSpendPence: 1000)
    )

    @Test func savingTheCardKeepsWhatTheAppDoesNotShow() async throws {
        var body = ProgrammeSaveBody(Self.discount, isActive: true)
        body.rename(reward: "£5.00 off")
        try await api.saveLoyaltyProgramme(body)
        let json = try #require(sent.last?.body)
        #expect(json["description"] as? String == "About")
        #expect(json["minSpendPence"] as? Int == 1000)
        #expect(json["autoEarnEnabled"] as? Bool == false)
        #expect(json["rewardType"] as? String == "FIXED_DISCOUNT")
        #expect(json["rewardValue"] as? Int == 500)
    }

    @Test func renamingADiscountMakesItCustom() {
        var body = ProgrammeSaveBody(Self.discount, isActive: true)
        body.rename(reward: "Free cut")
        #expect(body.rewardType == "CUSTOM")
        #expect(body.rewardValue == 0)
        #expect(body.minSpendPence == 1000)
    }

    @Test func unchangedTierKeepsItsDiscount() async throws {
        let tier = LoyaltyRewardTier(id: "t", rewardName: "10% off", visitsRequired: 20, sortOrder: 1,
                                     rewardType: "PERCENT_DISCOUNT", rewardValue: 10, minSpendPence: 300)
        try await api.addRewardTier(programId: "p", tier: tier, saved: tier)
        #expect(sent.last?.body?["rewardType"] as? String == "PERCENT_DISCOUNT")
        #expect(sent.last?.body?["rewardValue"] as? Int == 10)
        #expect(sent.last?.body?["minSpendPence"] as? Int == 300)

        var renamed = tier
        renamed.rewardName = "Free cut"
        try await api.addRewardTier(programId: "p", tier: renamed, saved: tier)
        #expect(sent.last?.body?["rewardType"] as? String == "CUSTOM")
    }

    @Test func joinedDateIsRead() async throws {
        reply { _ in (200, #"{"customers":[{"id":"m","customer_id":"c","joined_at":"2026-12-01T10:00:00Z"}],"total":1}"#) }
        let page = try await api.loyaltyCustomers(search: "", offersOnly: false)
        let customer = try #require(page.customers.first)
        #expect(LoyaltyCustomerSummary(customer, maxVisits: 10).createdAt == "2026-12-01T10:00:00Z")
    }

    // MARK: Scanner

    /// Pairing hands out token-1, token-2…; only `active` is accepted.
    private func scannerServer(active: String) {
        var paired = 0
        reply { seen in
            if seen.path == APIRoutes.Scanner.mobilePair {
                paired += 1
                return (200, #"{"deviceToken":"token-\#(paired)"}"#)
            }
            return seen.body?["deviceToken"] as? String == active
                ? (200, #"{"visitCount":4}"#) : (401, #"{"error":"Device not active."}"#)
        }
    }

    @Test func anotherUsersScannerTokenIsNotUsed() async throws {
        scannerServer(active: "token-1")
        KeychainManager.set(KeychainManager.scannerDeviceTokenKey, value: "theirs")
        KeychainManager.set(KeychainManager.scannerDeviceUserKey, value: "user-9")
        #expect(try await api.awardStamp(publicId: "x") == 4)
        #expect(!sent.contains { $0.body?["deviceToken"] as? String == "theirs" })
        // Kept for next time.
        #expect(try await api.awardStamp(publicId: "x") == 4)
        #expect(sent.filter { $0.path == APIRoutes.Scanner.mobilePair }.count == 1)
    }

    @Test func removedPhonePairsAgainOnce() async throws {
        scannerServer(active: "token-2")
        #expect(try await api.awardStamp(publicId: "x") == 4)

        scannerServer(active: "none")
        await #expect(throws: APIError.self) { _ = try await api.awardStamp(publicId: "x") }
        #expect(sent.filter { $0.path == APIRoutes.Scanner.award }.count == 2) // no endless retry
    }

    // MARK: Messages

    @Test(arguments: [
        (#"{"error":"already_today","message":"This card already has a stamp today."}"#, "This card already has a stamp today."),
        (#"{"error":"already_today"}"#, "already_today"),
        (#"{"error":"Invalid CSRF token","message":"Other"}"#, "Invalid CSRF token"),
        (#"{"message":"Only this"}"#, "Only this"),
    ])
    func readableMessageBeatsACode(json: String, expected: String) {
        #expect(APIClient.errorMessage(from: Data(json.utf8)) == expected)
    }
}
