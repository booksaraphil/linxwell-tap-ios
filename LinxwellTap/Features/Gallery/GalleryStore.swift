import Foundation
import Observation

/// The Gallery screen's state. Lives as long as the app, so the chosen location is remembered.
@Observable
@MainActor
final class GalleryStore {
    /// Galleries this person can manage. Empty = the Services tab shows no Gallery row.
    private(set) var places: [GalleryPlace] = []
    private(set) var page: GalleryPage?
    private(set) var tab: GalleryTab = .waiting
    private(set) var isLoading = false
    private(set) var loadError: String?
    private(set) var busyPhotoId: String?
    private(set) var isSavingSettings = false
    /// Short confirmation ("Photo is live").
    var notice: String?
    /// A change that failed.
    var actionError: String?

    private var chosenId: String?
    @ObservationIgnored private let backend: any GalleryBackend
    @ObservationIgnored private var latestLoad = 0
    @ObservationIgnored private var sessionGeneration: Int?

    init(backend: any GalleryBackend) {
        self.backend = backend
    }

    /// The gallery on screen; nil until one of several is chosen.
    var place: GalleryPlace? {
        places.first { $0.locationId == chosenId } ?? (places.count == 1 ? places.first : nil)
    }

    // MARK: - Places

    /// `generation` changes on sign-in, sign-out and switching business: nothing from before may stay.
    func loadPlaces(isSignedIn: Bool, generation: Int) async {
        if sessionGeneration != generation || !isSignedIn {
            places = []
            clearPage()
            tab = .waiting
        }
        sessionGeneration = generation
        guard isSignedIn else { return } // guests have no gallery
        do {
            let loaded = try await backend.places()
            guard sessionGeneration == generation else { return }
            places = loaded
        } catch {
            // The row stays as it was: hidden, or shown if the last answer had places.
        }
    }

    func choose(_ place: GalleryPlace) {
        guard place.locationId != self.place?.locationId else { return }
        chosenId = place.locationId
        clearPage()
    }

    func select(_ tab: GalleryTab) {
        guard tab != self.tab else { return }
        self.tab = tab
        page?.photos = []
        loadError = nil
        isLoading = true // the screen loads the new tab next
    }

    private func clearPage() {
        latestLoad += 1 // drops an answer still on its way
        page = nil
        loadError = nil
        isLoading = false
    }

    // MARK: - Photos

    /// Also renews the photo links, which last an hour.
    func load() async {
        guard let place else { return }
        latestLoad += 1
        let mine = latestLoad
        isLoading = true
        do {
            let loaded = try await backend.page(locationId: place.locationId, tab: tab)
            guard mine == latestLoad else { return } // a slower, older answer never replaces a newer one
            page = loaded
            loadError = nil
        } catch {
            guard mine == latestLoad else { return }
            if !GalleryRules.isCancellation(error) {
                loadError = GalleryText.placeError(GalleryRules.errorCode(error))
            }
        }
        isLoading = false
    }

    @discardableResult
    func perform(_ action: GalleryAction, on photo: GalleryPhoto) async -> Bool {
        let done = await change(photo) { [backend] locationId in
            try await backend.perform(action, photoId: photo.id, locationId: locationId)
        }
        if done { notice = GalleryText.done(action) }
        return done
    }

    func setItem(_ itemId: String?, on photo: GalleryPhoto) async {
        await change(photo) { [backend] locationId in
            try await backend.setItem(itemId, photoId: photo.id, locationId: locationId)
        }
    }

    @discardableResult
    private func change(_ photo: GalleryPhoto, _ request: (String) async throws -> Void) async -> Bool {
        guard busyPhotoId == nil, let place else { return false }
        busyPhotoId = photo.id
        defer { busyPhotoId = nil }
        var succeeded = false
        do {
            try await request(place.locationId)
            succeeded = true
        } catch {
            actionError = GalleryText.error(GalleryRules.errorCode(error))
        }
        await load() // even after a refusal: the photo may have changed
        return succeeded
    }

    // MARK: - Settings (owners)

    func setSwitch(_ key: GallerySwitch, to value: Bool) async {
        guard !isSavingSettings, let place, let before = page?.settings else { return }
        isSavingSettings = true
        defer { isSavingSettings = false }
        page?.settings?[key] = value
        do {
            let saved = try await backend.change(key, to: value, locationId: place.locationId)
            guard place == self.place else { return }
            page?.settings = saved
        } catch {
            guard place == self.place else { return }
            page?.settings = before
            actionError = GalleryText.placeError(GalleryRules.errorCode(error))
        }
        await load()
    }

    // MARK: - Upload

    /// Nil when it worked, otherwise what to tell the person.
    func upload(_ jpeg: Data, consent: Bool, social: Bool, itemId: String?) async -> String? {
        guard let place else { return GalleryText.error(nil) }
        do {
            let reply = try await backend.upload(jpeg, fields: GalleryRules.uploadFields(
                locationId: place.locationId, consent: consent, social: social, itemId: itemId))
            let live = reply.live ?? false
            let warnings = (reply.warnings ?? []).compactMap(GalleryText.warning)
            notice = ([GalleryText.uploaded(live: live)] + warnings).joined(separator: "\n")
            tab = live ? .live : .waiting
            await load()
            return nil
        } catch {
            if GalleryRules.mayHaveArrived(error) {
                await load()
                return GalleryText.uploadUncertain
            }
            return GalleryText.error(GalleryRules.errorCode(error))
        }
    }
}
