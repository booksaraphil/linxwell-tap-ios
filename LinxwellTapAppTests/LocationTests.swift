import SwiftUI
import Testing
import UIKit
@testable import LinxwellTapApp

/// In the same suite as the loyalty tests: they share its stub, so must not run alongside them.
extension LoyaltyRequestTests {
    nonisolated fileprivate static let full = #"""
    {"locations":[
      {"id":"a","name":"High Street","isPrimary":true,"businessId":"b1","businessName":"Nails","email":"hi@example.com",
       "telephone":null,"timezone":"Europe/London",
       "address":{"line1":"1 High St","line2":null,"city":"Leeds","postcode":"LS1","country":"United Kingdom"}},
      {"id":"b","name":"Cafe","isPrimary":false,"businessId":"b2","businessName":"Cafe","address":{}},
      {"id":"c","name":"Station","isPrimary":false,"businessId":"b1","businessName":"Nails"}]}
    """#

    private func serve(_ locations: String = LoyaltyRequestTests.full,
                       _ answer: @escaping (LoyaltyStub.Seen) -> LoyaltyStub.Reply = { _ in (200, "{}") }) {
        LoyaltyStub.reset { $0.path == "/api/locations" && $0.method == "GET" ? (200, locations) : answer($0) }
    }

    /// The same phone after a relaunch.
    private func relaunched(userId: String = "user-1") -> APIClient {
        let session = SessionStore(defaults: Self.defaults)
        session.setClerkTokenProvider { _ in "jwt" }
        session.setSession(userId: userId, tenantId: "tenant", role: .owner, onboardingComplete: true)
        return APIClient(session: session, baseURL: "https://loyalty.test")
    }

    // MARK: Reading and editing

    @Test func addressIsReadFromItsNestedObject() async throws {
        serve()
        let location = try #require(try await api.fetchLocations().first)
        #expect(location.addressSummary == "1 High St, Leeds, LS1")
        #expect(LocationDetails(location).country == "United Kingdom")
    }

    @Test func editSendsOnlyWhatChanged() async throws {
        serve()
        let store = LocationStore(api: api)
        await store.load()
        let location = try #require(store.locations.first)
        var form = LocationDetails(location)
        form.telephone = " 0113 "
        form.email = ""
        try await store.update(location, with: LocationUpdateBody(form, from: LocationDetails(location)))
        let save = try #require(sent.last)
        #expect(save.method == "PUT")
        #expect(save.path == "/api/locations/a")
        #expect(save.body == ["telephone": "0113", "email": ""])
    }

    // MARK: Switching

    @Test func switchingIsSavedOnThePhoneAndNeverSent() async throws {
        serve()
        _ = try await api.fetchLocations()
        session.selectLocation("c")
        #expect(sent.isEmpty) // no PATCH: that would change the account's primary location

        let later = relaunched()
        _ = try await later.fetchLocations()
        #expect(later.session.currentLocationId == "c")

        let someoneElse = relaunched(userId: "user-2")
        _ = try await someoneElse.fetchLocations()
        #expect(someoneElse.session.currentLocationId == "a")
    }

    @Test func aSavedLocationThatIsGoneFallsBackToTheFirst() async throws {
        session.selectLocation("deleted")
        serve()
        _ = try await api.fetchLocations()
        #expect(session.currentLocationId == "a")
    }

    @Test func signingOutForgetsTheSavedLocation() async throws {
        session.selectLocation("c")
        session.clearSession()
        #expect(relaunched().session.savedLocationId == nil)
    }

    @Test func unsavedEditsAreAskedAboutBeforeSwitching() {
        session.selectLocation("a")
        let router = AppRouter()
        let edits = UnsavedEdits()
        edits.exist = true
        router.track(edits)
        router.profilePath = [.wifi]
        #expect(!router.switchLocation(to: "b", session: session))
        #expect(router.pendingLocationId == "b")
        #expect(session.currentLocationId == "a")

        router.openMyBusiness()
        #expect(router.profilePath == [.wifi, .myBusiness])

        router.profilePath = [] // the screen was closed, so there is nothing left to lose
        #expect(router.switchLocation(to: "b", session: session))
        #expect(session.currentLocationId == "b")
    }

    @Test func switchingClosesOnlyTheLocationsOwnScreens() {
        let router = AppRouter()
        router.profilePath = [.myBusiness, .business(id: "b1")]
        router.servicesPath = [.menuDetail(menuId: "m")]
        router.closeLocationScreens()
        #expect(router.profilePath == [.myBusiness, .business(id: "b1")])
        #expect(router.servicesPath.isEmpty)
        router.profilePath = [.devices, .deviceDetail(publicId: "x")]
        router.closeLocationScreens()
        #expect(router.profilePath.isEmpty)
    }

    // MARK: Which requests carry the location

    @Test func onlyLocationEndpointsAreScoped() {
        let scoped = { APIClient.scopedToLocation($0, locationId: "a") }
        #expect(scoped("/api/tap/page-config") == "/api/tap/page-config?locationId=a")
        #expect(scoped("/api/feedback?status=new") == "/api/feedback?status=new&locationId=a")
        #expect(scoped("/api/devices") == "/api/devices?locationId=a")
        #expect(scoped("/api/devices?locationId=") == "/api/devices?locationId=")
        for path in ["/api/feedback/123", "/api/devices/x", "/api/reviews?page=1", "/api/locations", "/api/feedback/insights"] {
            #expect(scoped(path) == path)
        }
    }

    @Test func screensLoadingTogetherShareOneLocationRequest() async throws {
        serve()
        async let first = api.currentLocationId()
        async let second = api.currentLocationId()
        #expect(try await [first, second] == ["a", "a"])
        #expect(LoyaltyStub.seen.map { "\($0.method) \($0.path)" } == ["GET /api/locations"])
    }

    private static func page(_ id: String) -> String {
        #"{"config":{"actions":[]},"experience":{"id":"\#(id)","name":"Page"}}"#
    }

    @Test func pageSavesGoToTheLocationTheyWereLoadedFrom() async throws {
        serve { $0.method == "GET" ? (200, Self.page("a")) : (200, "{}") }
        let store = PageConfigStore()
        await store.load(api: api, session: session)
        session.selectLocation("b")
        try await store.update(PageConfigUpdate(tagline: "Hi"), api: api, session: session)
        #expect(sent.first { $0.method == "PUT" }?.query == "locationId=a")
        #expect(sent.last?.query == "locationId=b") // then shows the new location
    }

    @Test func nothingIsSavedBeforeThePageHasLoaded() async {
        serve()
        await #expect(throws: APIError.self) {
            try await PageConfigStore().update(PageConfigUpdate(actions: []), api: api, session: session)
        }
        #expect(sent.isEmpty)
    }

    // MARK: Businesses

    @Test func locationsAreGroupedInServerOrder() async throws {
        serve()
        let businesses = [TapBusiness(id: "b3", name: "Empty", isDefault: false), TapBusiness(id: "b1", name: "Nails", isDefault: true)]
        let groups = BusinessGroup.groups(try await api.fetchLocations(), businesses: businesses)
        #expect(groups.map(\.name) == ["Nails", "Cafe", "Empty"])
        #expect(groups.map { $0.locations.map(\.id) } == [["a", "c"], ["b"], []])
    }

    @Test func addingALocationSendsItsBusinessAndAddress() async throws {
        serve { _ in (201, #"{"success":true,"locationId":"new"}"#) }
        let id = try await LocationStore(api: api).addLocation(
            LocationCreateBody(name: "New", businessId: "b1", addressLine1: "2 Low St", city: "York", postcode: nil))
        #expect(id == "new")
        #expect(sent.last?.body == ["name": "New", "businessId": "b1", "addressLine1": "2 Low St", "city": "York",
                                    "country": "United Kingdom"])
    }

    @Test func aNewBusinessOpensItsFirstLocation() async throws {
        serve { $0.method == "POST" ? (201, #"{"business":{"id":"b2","name":"Cafe"}}"#) : (200, #"{"businesses":[]}"#) }
        let id = try await LocationStore(api: api).addBusiness(BusinessCreateBody(name: "Cafe", businessType: "Cafe"))
        #expect(id == "b")
        #expect(sent.first?.body == ["name": "Cafe", "businessType": "Cafe"])
    }

    @Test func removingTheCurrentLocationMovesToTheFirst() async throws {
        serve()
        let store = LocationStore(api: api)
        await store.load()
        session.selectLocation("c")
        serve(Self.full.replacingOccurrences(of: #""id":"c""#, with: #""id":"d""#))
        try await store.remove(try #require(store.current))
        #expect(sent.last?.method == "DELETE")
        #expect(session.currentLocationId == "a")
    }

    @Test func aRefusedRemovalShowsTheServersReason() async throws {
        serve { _ in (409, #"{"error":"This location is used by 1 Tap. Reassign them before deleting.","assignedDevices":["x"]}"#) }
        let store = LocationStore(api: api)
        await store.load()
        let location = try #require(store.locations.last)
        do {
            try await store.remove(location)
            Issue.record("Expected a refusal")
        } catch {
            #expect(error.localizedDescription == "This location is used by 1 Tap. Reassign them before deleting.")
        }
        #expect(store.locations.count == 3)
    }

    @Test func sharedLoyaltyCardsAreRecognised() async throws {
        serve { _ in (200, #"{"schemes":[{"locationId":"a","assignedLocations":[{"id":"a"},{"id":"c"}]},{"locationId":"b","assignedLocations":[{"id":"b"}]}]}"#) }
        let store = LocationStore(api: api)
        await store.load()
        var cards: [LocationStore.LoyaltyCard] = []
        for location in store.locations { cards.append(try await store.loyaltyCard(of: location)) }
        #expect(cards == [.shared, .own, .borrowed])
    }

    @Test func invitesSayWhichLocations() async throws {
        serve()
        try await api.inviteTeamMember(email: "sam@example.com", role: "viewer", locationIds: ["b"])
        #expect(sent.last?.path == "/api/team/invites")
        #expect(sent.last?.body == ["email": "sam@example.com", "role": "viewer", "location_ids": ["b"]])
    }

    // MARK: On screen

    nonisolated fileprivate static let single = #"""
    {"locations":[{"id":"a","name":"High Street","isPrimary":true,"businessId":"b1","businessName":"Nails"}]}
    """#

    /// Really opens each screen: one missing an environment object crashes only when shown.
    @Test(arguments: [LoyaltyRequestTests.single, LoyaltyRequestTests.full])
    func switcherAndMyBusinessScreensOpen(locations: String) async throws {
        serve(locations) { seen in
            guard seen.path == "/api/page-live" else { return (200, "{}") }
            return (200, #"{"locationId":"a","state":"trial","live":true,"endsAt":"2027-01-22T12:00:00.000Z","publicUrl":"https://x.test/abc","previewUrl":"/preview?token=1","startsTrial":false,"hasBilling":true}"#)
        }
        let store = LocationStore(api: api)
        await store.load()
        let pageLive = PageLiveStore(api: api)
        let router = AppRouter()
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        func show(_ view: some View) {
            window.rootViewController = UIHostingController(rootView: view
                .environment(pageLive).environment(session).environment(api).environment(store).environment(AuthManager(session: session))
                .environment(FeatureManager()).environment(PermissionsManager()).environment(PageConfigStore())
                .environment(PushNotificationManager()))
            window.makeKeyAndVisible()
        }
        func waitUntil(_ isTrue: () -> Bool) async throws -> Bool {
            for _ in 0..<100 where !isTrue() { try await Task.sleep(for: .milliseconds(100)) }
            return isTrue()
        }
        defer { window.isHidden = true }

        show(TabShell(router: router))
        for tab in Tab.allCases {
            router.selectedTab = tab
            try await Task.sleep(for: .milliseconds(300))
        }
        for route in [ProfileRoute.myBusiness, .business(id: "b1"), .team] {
            router.openProfile(route)
            try await Task.sleep(for: .milliseconds(500))
        }
        router.addLocation = AddLocationRequest()
        #expect(try await waitUntil { window.rootViewController?.presentedViewController != nil })
        try await Task.sleep(for: .milliseconds(500))
        #expect(pageLive.page?.live == true)

        show(PagePreviewView())
        try await Task.sleep(for: .milliseconds(500))
        show(EditLocationSheet(location: try #require(store.locations.first)))
        try await Task.sleep(for: .milliseconds(500))
    }
}
