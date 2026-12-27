import Foundation
import Testing
@testable import LinxwellTapApp

/// Answers requests to `loyalty.test` inside the app, so nothing reaches a network.
final class LoyaltyStub: URLProtocol {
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
    let session = SessionStore(defaults: LoyaltyRequestTests.defaults)
    let api: APIClient
    /// Not the app's own settings.
    static let defaults = UserDefaults(suiteName: "location-tests")!
    private static let locations = #"{"locations":[{"id":"loc-2","name":"Two","isPrimary":true},{"id":"loc-1","name":"One","isPrimary":false}]}"#

    init() {
        URLProtocol.registerClass(LoyaltyStub.self)
        Self.defaults.removePersistentDomain(forName: "location-tests")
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
    func reply(_ answer: @escaping (LoyaltyStub.Seen) -> LoyaltyStub.Reply) {
        LoyaltyStub.reset { $0.path == "/api/locations" ? (200, Self.locations) : answer($0) }
    }

    var sent: [LoyaltyStub.Seen] { LoyaltyStub.seen.filter { !($0.path == "/api/locations" && $0.method == "GET") } }

    // MARK: Location

    @Test func readsUseTheFirstLocationNotTheTenant() async throws {
        reply { _ in (200, #"{"programme":null}"#) }
        _ = try await api.loyaltyProgramme()
        _ = try await api.loyaltyProgramme()
        #expect(sent.map(\.query) == ["locationId=loc-2", "locationId=loc-2"])
        #expect(LoyaltyStub.seen.count == 3) // locations fetched once
    }

    @Test func everySaveHasTheLocationInItsBody() async throws {
        reply { $0.path.hasSuffix("/stamp") ? (200, #"{"visitCount":3}"#) : (200, #"{"automations":[]}"#) }
        let new = LoyaltyCardForm(nil, businessName: "Card")
        try await api.saveLoyaltyCard(new.body(since: new))
        try await api.saveLoyaltySegments(LoyaltySegments())
        try await api.createCampaign(CreateCampaignBody(segment: "all", rewardText: "Tea", subjectLine: nil, timing: "now",
                                                        validDays: 30, remindBeforeExpiry: true))
        try await api.toggleAutomation(.welcome, isEnabled: true)
        try await api.setStamps(on: false)
        #expect(try await api.stampCustomer("c1", anyway: false) == .added(visitCount: 3))

        let saves = sent.filter { $0.method != "GET" }
        #expect(saves.map(\.path) == ["/api/loyalty/programme", "/api/loyalty/segments", "/api/loyalty/campaigns",
                                      "/api/loyalty/automations", "/api/loyalty/programme", "/api/loyalty/customers/c1/stamp"])
        for save in saves { #expect(save.body?["locationId"] as? String == "loc-2", "\(save.path)") }
        #expect(saves[2].body?["rewardText"] as? String == "Tea") // the rest of the body survives
    }

    @Test func switchingLocationMovesLoyaltyAndResetsItsScreens() async throws {
        reply { _ in (200, #"{"programme":null}"#) }
        _ = try await api.loyaltyProgramme()
        let revision = session.locationRevision
        session.selectLocation("loc-1")
        _ = try await api.loyaltyProgramme()
        #expect(sent.last?.query == "locationId=loc-1")
        #expect(session.locationRevision == revision + 1)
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

    /// Turned off, with a discount and an extra reward.
    private static let paused = LoyaltyProgramme(
        id: "p", name: "Card", description: "About", isActive: false, autoEarnEnabled: false, cooldown: "1h",
        passAppearance: PassAppearance(coverUrl: "https://x.test/c.jpg", lockScreenMessage: "Hi"),
        rewardTiers: [LoyaltyRewardTier(id: "main", rewardName: "£5.00 off", visitsRequired: 8, sortOrder: 0, rewardType: "FIXED_DISCOUNT", rewardValue: 500),
                      LoyaltyRewardTier(id: "t2", rewardName: "Free cut", visitsRequired: 16, sortOrder: 1, rewardType: "CUSTOM", rewardValue: 0)]
    )

    @Test func savingAPausedCardDoesNotTurnItOn() async throws {
        let saved = LoyaltyCardForm(Self.paused, businessName: "Two")
        var form = saved
        form.name = "New name"
        try await api.saveLoyaltyCard(form.body(since: saved))
        let json = try #require(sent.last?.body)
        #expect(json["isActive"] == nil)
        #expect(json["name"] as? String == "New name")
        #expect(json["cooldown"] as? String == "1h")
        #expect(json["rewardType"] as? String == "FIXED_DISCOUNT")
        #expect(json["rewardValue"] as? Int == 500)
        #expect((json["levels"] as? [Any])?.isEmpty == true) // nothing changed there
    }

    @Test func aNewCardStartsOnOneStampADay() {
        let new = LoyaltyCardForm(nil, businessName: "")
        #expect(new.body(since: new).cooldown == "day")
        #expect(["none", "1h", "4h", "day", "12h", "24h"].map { LoyaltyCardForm.Frequency(cooldown: $0) } == [.unlimited, .hourly, .fourHourly, .daily, .daily, .daily])
    }

    @Test func turningStampsOffSendsNothingElse() async throws {
        try await api.setStamps(on: false)
        #expect(sent.last?.body == ["locationId": "loc-2", "isActive": false])
    }

    @Test func onlyChangedAndNewRewardsAreSent() throws {
        let saved = LoyaltyCardForm(Self.paused, businessName: "")
        var form = saved
        form.rewards[1].stamps = 20
        form.addReward()
        form.rewards[2].kind = .percent
        form.rewards[2].amount = "12,5"
        let levels = form.body(since: saved).levels
        #expect(levels == [.init(id: "t2", rewardType: "CUSTOM", rewardValue: 0, rewardName: "Free cut", visitsRequired: 20),
                           .init(id: nil, rewardType: "PERCENT_DISCOUNT", rewardValue: 12.5, rewardName: "", visitsRequired: 40)])
        #expect(form.problem == nil)
        #expect(form.stampsWarning(since: saved) != nil)
    }

    @Test func aSaveWhoseAnswerWasLostIsRecognised() {
        var form = LoyaltyCardForm(Self.paused, businessName: "")
        form.addReward()
        form.rewards[2].name = "Free colour"
        var stored = Self.paused
        #expect(!LoyaltyCardForm(stored, businessName: "").isSameCard(as: form))
        stored.rewardTiers?.append(LoyaltyRewardTier(id: "t3", rewardName: "Free colour", visitsRequired: 32, sortOrder: 2, rewardType: "CUSTOM", rewardValue: 0))
        #expect(LoyaltyCardForm(stored, businessName: "").isSameCard(as: form))
    }

    @Test func aCardWithoutColoursShowsTheServersOwn() {
        let form = LoyaltyCardForm(Self.paused, businessName: "")
        #expect(form.look.bgColor == "#F6F8FC")
        #expect(form.look.textColor == "#244054")
        #expect(!form.isHardToRead)
    }

    @Test func whatCannotBeSavedIsSaid() {
        var form = LoyaltyCardForm(nil, businessName: "Two")
        #expect(form.problem != nil) // no reward yet
        form.rewards[0].name = "Tea"
        #expect(form.problem == nil)
        form.showNearby = true
        #expect(form.problem != nil) // nowhere to show it
        form.place = (51.5, -0.12)
        #expect(form.problem == nil)
        form.rewards[0].kind = .percent
        form.rewards[0].amount = "101"
        #expect(form.problem != nil)
    }

    // MARK: Rewards and stamps

    @Test func removingAnEarnedRewardAsksFirst() async throws {
        reply { $0.body?["confirm"] as? Bool == true ? (200, "{}") : (409, #"{"error":"rewards_waiting","members":3}"#) }
        #expect(try await api.removeReward("t2", confirm: false) == 3)
        #expect(try await api.removeReward("t2", confirm: true) == nil)
        #expect(sent.last?.method == "DELETE")
        #expect(sent.last?.body == ["locationId": "loc-2", "id": "t2", "confirm": true])
    }

    @Test func aFailedRemovalIsNotHidden() async {
        reply { _ in (500, #"{"error":"Failed to delete tier."}"#) }
        await #expect(throws: APIError.self) { _ = try await api.removeReward("t2", confirm: false) }
    }

    @Test func aStampTooSoonIsAskedAbout() async throws {
        reply { $0.body?["force"] as? Bool == true ? (200, #"{"success":true,"visitCount":5}"#)
            : (422, #"{"error":"cooldown","visitCount":4,"lastStampAt":"2026-12-27T09:00:00+00:00","cooldown":"day"}"#) }
        #expect(try await api.stampCustomer("c1", anyway: false) == .tooSoon(last: "2026-12-27T09:00:00+00:00", frequency: .daily))
        #expect(try await api.stampCustomer("c1", anyway: true) == .added(visitCount: 5))
        reply { _ in (422, #"{"error":"already_today","visitCount":4}"#) }
        #expect(try await api.stampCustomer("c1", anyway: true) == .refused(code: "already_today"))
    }

    @Test(arguments: [("ok", LoyaltyRedeemResult.used), ("duplicate", .used), ("none_available", .noneReady), ("reward_not_found", .removed)])
    func usingARewardReadsTheStatusNotTheCode(status: String, expected: LoyaltyRedeemResult) async throws {
        reply { _ in (200, #"{"status":"\#(status)","rewardsAvailable":null}"#) }
        #expect(try await api.redeemReward("r", customerId: "c1", requestId: "q") == expected)
        #expect(sent.last?.path == "/api/loyalty/customers/c1/redeem")
        #expect(sent.last?.body == ["locationId": "loc-2", "rewardDefinitionId": "r", "requestId": "q"])
    }

    @Test func aCustomersRewardsAreRead() async throws {
        reply { _ in (200, #"{"history":[{"type":"reward_redeemed","actor":"staff","byName":"Ana","rewardName":"Free polish","date":"2026-12-27T18:20:00+00:00"}],"membership":{"visit_count":12,"updated_at":"2026-12-27T18:20:00+00:00"},"rewards":[{"rewardDefinitionId":"r","rewardName":"Free polish","visitsRequired":5,"earned":2,"redeemed":1,"available":1,"progress":2}]}"#) }
        let detail = try await api.loyaltyCustomer("c1")
        #expect(detail.membership?.visitCount == 12)
        #expect(detail.rewards?.first?.available == 1)
        #expect(detail.rewards?.first?.progress == 2)
        #expect(detail.history.first?.byName == "Ana")
    }

    @Test func joinedDateIsRead() async throws {
        reply { _ in (200, #"{"customers":[{"id":"m","customer_id":"c","joined_at":"2026-12-01T10:00:00Z"}],"total":1}"#) }
        let page = try await api.loyaltyCustomers(search: "", offersOnly: false)
        let customer = try #require(page.customers.first)
        #expect(LoyaltyCustomerSummary(customer)?.createdAt == "2026-12-01T10:00:00Z")
        #expect(LoyaltyCustomerSummary(customer)?.customerId == "c") // not the membership's id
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
