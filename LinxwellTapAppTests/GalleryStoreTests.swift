import Foundation
import Testing
@testable import LinxwellTapApp

@MainActor
private final class FakeBackend: GalleryBackend {
    var placeIds = ["1"]
    var failure: Error?
    var placesFailure: Error?
    var uploadReply = GalleryUploadReply(live: true, warnings: nil)
    var savedSettings = GallerySettings(enabled: true, clientUploadsEnabled: false, autoApprove: true)
    private(set) var pageCalls: [(locationId: String, tab: GalleryTab)] = []
    /// When on, each list request waits for `answer`.
    var holdsPages = false
    private var held: [CheckedContinuation<GalleryPage, Error>] = []

    static func page(_ photoId: String) -> GalleryPage {
        GalleryPage(photos: [GalleryPhoto(id: photoId, status: "pending")], counts: GalleryCounts(waiting: 1),
                    settings: GallerySettings(enabled: false, clientUploadsEnabled: false, autoApprove: true), role: "owner", minLive: 6)
    }

    /// Waits until that many list requests are held.
    func waitForHeld(_ count: Int) async {
        for _ in 0..<10_000 where held.count < count { await Task.yield() }
        #expect(held.count == count)
    }
    func answer(_ index: Int, _ photoId: String) { held[index].resume(returning: Self.page(photoId)) }

    func places() async throws -> [GalleryPlace] {
        if let placesFailure { throw placesFailure }
        return placeIds.map { GalleryPlace(locationId: $0, name: "Place \($0)") }
    }
    func page(locationId: String, tab: GalleryTab) async throws -> GalleryPage {
        pageCalls.append((locationId, tab))
        if holdsPages { return try await withCheckedThrowingContinuation { held.append($0) } }
        return Self.page("p")
    }
    func perform(_ action: GalleryAction, photoId: String, locationId: String) async throws { if let failure { throw failure } }
    func setItem(_ itemId: String?, photoId: String, locationId: String) async throws { if let failure { throw failure } }
    func change(_ key: GallerySwitch, to value: Bool, locationId: String) async throws -> GallerySettings {
        if let failure { throw failure }
        return savedSettings
    }
    func upload(_ jpeg: Data, fields: [String: String]) async throws -> GalleryUploadReply {
        if let failure { throw failure }
        return uploadReply
    }
}

@MainActor
struct GalleryStoreTests {
    private let backend = FakeBackend()
    private let store: GalleryStore

    init() { store = GalleryStore(backend: backend) }

    private func refusal(_ code: String) -> APIError { .httpError(status: 409, path: "/", message: code) }
    private func open() async {
        await store.loadPlaces(isSignedIn: true, generation: 1)
        await store.load()
    }

    // MARK: Places

    @Test func onePlaceOpensItself() async {
        await open()
        #expect(store.place?.locationId == "1")
        #expect(store.page?.photos.map(\.id) == ["p"])
    }

    @Test func severalPlacesAskAndTheChoiceIsRemembered() async throws {
        backend.placeIds = ["1", "2"]
        await open()
        #expect(store.place == nil)
        #expect(backend.pageCalls.isEmpty)
        store.choose(try #require(store.places.last))
        await store.load()
        await store.loadPlaces(isSignedIn: true, generation: 1)
        #expect(store.place?.locationId == "2")
        #expect(backend.pageCalls.map(\.locationId) == ["2"])
    }

    @Test func guestsHaveNoGallery() async {
        await store.loadPlaces(isSignedIn: false, generation: 1)
        #expect(store.places.isEmpty)
    }

    @Test func signingOutClearsEverything() async {
        await open()
        await store.loadPlaces(isSignedIn: false, generation: 2)
        #expect(store.places.isEmpty)
        #expect(store.page == nil)
    }

    @Test func failedPlacesKeepTheRowOnlyForTheSameSession() async {
        await open()
        backend.placesFailure = URLError(.notConnectedToInternet)
        await store.loadPlaces(isSignedIn: true, generation: 1)
        #expect(store.places.count == 1)
        await store.loadPlaces(isSignedIn: true, generation: 2) // someone else may be signed in
        #expect(store.places.isEmpty)
    }

    // MARK: Loading

    @Test func olderAnswerNeverReplacesANewerOne() async {
        await store.loadPlaces(isSignedIn: true, generation: 1)
        backend.holdsPages = true
        let first = Task { await store.load() }
        await backend.waitForHeld(1)
        let second = Task { await store.load() }
        await backend.waitForHeld(2)
        backend.answer(1, "newer")
        await second.value
        backend.answer(0, "older")
        await first.value
        #expect(store.page?.photos.map(\.id) == ["newer"])
        #expect(!store.isLoading)
    }

    @Test func answerAfterSigningOutIsDropped() async {
        await store.loadPlaces(isSignedIn: true, generation: 1)
        backend.holdsPages = true
        let load = Task { await store.load() }
        await backend.waitForHeld(1)
        await store.loadPlaces(isSignedIn: false, generation: 2)
        backend.answer(0, "late")
        await load.value
        #expect(store.page == nil)
    }

    @Test func switchingTabHidesTheOldPhotos() async {
        await open()
        store.select(.live)
        #expect(store.page?.photos.isEmpty == true)
        #expect(store.isLoading)
        await store.load()
        #expect(backend.pageCalls.last?.tab == .live)
        #expect(!store.isLoading)
    }

    // MARK: Changes

    @Test func actionReloadsAndConfirms() async throws {
        await open()
        let done = await store.perform(.approve, on: try #require(store.page?.photos.first))
        #expect(done)
        #expect(store.notice == GalleryText.done(.approve))
        #expect(backend.pageCalls.count == 2)
        #expect(store.busyPhotoId == nil)
    }

    @Test func refusedActionExplainsAndReloads() async throws {
        await open()
        backend.failure = refusal("not_allowed")
        let done = await store.perform(.approve, on: try #require(store.page?.photos.first))
        #expect(!done)
        #expect(store.actionError == GalleryText.error("not_allowed"))
        #expect(store.notice == nil)
        #expect(backend.pageCalls.count == 2)
    }

    @Test func refusedSettingSwitchesBack() async {
        await open()
        backend.failure = refusal("tap_not_live")
        backend.holdsPages = true // so the reload can't hide a switch left on
        let change = Task { await store.setSwitch(.enabled, to: true) }
        await backend.waitForHeld(1)
        #expect(store.page?.settings?[.enabled] == false)
        #expect(store.actionError == GalleryText.error("tap_not_live"))
        backend.answer(0, "p")
        await change.value
        #expect(!store.isSavingSettings)
    }

    @Test func savedSettingComesFromTheServer() async {
        await open()
        backend.holdsPages = true
        let change = Task { await store.setSwitch(.enabled, to: true) }
        await backend.waitForHeld(1)
        #expect(store.page?.settings == backend.savedSettings)
        backend.answer(0, "p")
        await change.value
    }

    // MARK: Upload

    @Test func uploadOpensTheTabThePhotoIsIn() async {
        await open()
        backend.uploadReply = GalleryUploadReply(live: true, warnings: ["dark", "a_warning_added_later"])
        #expect(await store.upload(Data(), consent: true, social: false, itemId: nil) == nil)
        #expect(store.tab == .live)
        #expect(store.notice == [GalleryText.uploaded(live: true), GalleryText.warning("dark")!].joined(separator: "\n"))
        backend.uploadReply = GalleryUploadReply(live: false, warnings: nil)
        #expect(await store.upload(Data(), consent: true, social: false, itemId: nil) == nil)
        #expect(store.tab == .waiting)
    }

    @Test func failedUploadSaysWhy() async {
        await open()
        backend.failure = refusal("too_many")
        #expect(await store.upload(Data(), consent: true, social: false, itemId: nil) == GalleryText.error("too_many"))
        backend.failure = URLError(.timedOut)
        #expect(await store.upload(Data(), consent: true, social: false, itemId: nil) == GalleryText.uploadUncertain)
    }
}
