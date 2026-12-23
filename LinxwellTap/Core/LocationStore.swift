import Foundation
import Observation

// MARK: - Models

/// Location as returned by `/api/locations`. Reading nests the address; writing is flat
/// (see `LocationUpdateBody`).
struct TapLocation: Decodable, Identifiable, Hashable {
    struct Address: Decodable, Hashable {
        let line1: String?
        let line2: String?
        let city: String?
        let postcode: String?
        let country: String?
    }

    static let defaultTimezone = "Europe/London"

    let id: String
    let name: String
    let email: String?
    let telephone: String?
    let timezone: String?
    let address: Address?
    /// The account's main location: used by Taps that have none. Not the one selected here.
    let isPrimary: Bool?
    let businessId: String?
    let businessName: String?

    var addressSummary: String {
        [address?.line1, address?.line2, address?.city, address?.postcode]
            .compactMap { $0?.nilIfBlank }
            .joined(separator: ", ")
    }
}

struct TapBusiness: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let isDefault: Bool?
}

/// A business and its locations, as shown in the switcher and on My business.
struct BusinessGroup: Identifiable, Hashable {
    /// Nil for locations saved without a business, and for guests.
    let businessId: String?
    let name: String
    var locations: [TapLocation]

    var id: String { businessId ?? "none" }

    var locationCount: String { t("tapMobile.team.locationLabel", ["count": locations.count]) }

    /// Keeps the server's order (primary first, then oldest). Businesses with no location go last.
    static func groups(_ locations: [TapLocation], businesses: [TapBusiness] = []) -> [BusinessGroup] {
        let fallback = businesses.first { $0.isDefault == true }
        var groups: [BusinessGroup] = []
        for location in locations {
            let businessId = location.businessId?.nilIfBlank ?? fallback?.id
            if let index = groups.firstIndex(where: { $0.businessId == businessId }) {
                groups[index].locations.append(location)
            } else {
                let name = location.businessName?.nilIfBlank ?? businesses.first { $0.id == businessId }?.name
                groups.append(BusinessGroup(businessId: businessId, name: name ?? t("tapMobile.locations.defaultBusiness"),
                                            locations: [location]))
            }
        }
        let used = Set(groups.compactMap(\.businessId))
        return groups + businesses.filter { !used.contains($0.id) }.map {
            BusinessGroup(businessId: $0.id, name: $0.name, locations: [])
        }
    }
}

// MARK: - Request bodies

/// The fields of the edit form.
struct LocationDetails: Equatable {
    var name = ""
    var email = ""
    var telephone = ""
    var addressLine1 = ""
    var addressLine2 = ""
    var city = ""
    var postcode = ""
    var country = ""
    var timezone = TapLocation.defaultTimezone

    init(_ location: TapLocation) {
        name = location.name
        email = location.email ?? ""
        telephone = location.telephone ?? ""
        addressLine1 = location.address?.line1 ?? ""
        addressLine2 = location.address?.line2 ?? ""
        city = location.address?.city ?? ""
        postcode = location.address?.postcode ?? ""
        country = location.address?.country ?? ""
        timezone = location.timezone?.nilIfBlank ?? TapLocation.defaultTimezone
    }
}

/// Only the fields that changed, so an edit can't blank out details the app failed to read.
struct LocationUpdateBody: Encodable, Equatable {
    var name: String?
    var email: String?
    var telephone: String?
    var addressLine1: String?
    var addressLine2: String?
    var city: String?
    var postcode: String?
    var country: String?
    var timezone: String?

    init(_ new: LocationDetails, from old: LocationDetails) {
        func changed(_ field: KeyPath<LocationDetails, String>) -> String? {
            let value = new[keyPath: field].trimmed
            return value == old[keyPath: field].trimmed ? nil : value
        }
        name = changed(\.name)
        email = changed(\.email)
        telephone = changed(\.telephone)
        addressLine1 = changed(\.addressLine1)
        addressLine2 = changed(\.addressLine2)
        city = changed(\.city)
        postcode = changed(\.postcode)
        country = changed(\.country)
        timezone = changed(\.timezone)
    }
}

struct LocationCreateBody: Encodable {
    var name: String
    var businessId: String?
    var addressLine1: String?
    var city: String?
    var postcode: String?
    var country = "United Kingdom"
}

struct BusinessCreateBody: Encodable {
    var name: String
    /// English label: the server uses it to choose "Menu" or "Services".
    var businessType: String

    static let types = ["Salon", "Barbershop", "Spa", "Nails", "Clinic", "Restaurant", "Cafe", "Bar",
                        "Pub", "Gym", "Studio", "Hotel", "Shop", "Retail", "Other"]
}

private struct BusinessRenameBody: Encodable { let name: String }
private struct LocationsResponse: Decodable { let locations: [TapLocation]? }
private struct BusinessesResponse: Decodable { let businesses: [TapBusiness]? }
private struct CreatedLocation: Decodable { let locationId: String }
private struct CreatedBusiness: Decodable { let business: TapBusiness }

private struct LoyaltySchemes: Decodable {
    struct Scheme: Decodable {
        struct Place: Decodable { let id: String }
        let locationId: String
        let assignedLocations: [Place]
    }
    let schemes: [Scheme]
}

// MARK: - API

extension APIClient {
    /// Also settles which location the app works in: the one saved on this phone if it still
    /// exists, otherwise the first.
    @MainActor
    func fetchLocations() async throws -> [TapLocation] {
        let (generation, revision) = (session.generation, session.locationRevision)
        let response: LocationsResponse = try await get(APIRoutes.Locations.list)
        let locations = response.locations ?? []
        // An answer from before a switch or sign-out must not bring the old location back.
        if session.generation == generation, session.locationRevision == revision {
            let saved = locations.first { $0.id == session.savedLocationId }
            session.setCurrentLocation((saved ?? locations.first)?.id)
        }
        return locations
    }
}

// MARK: - Store

/// The account's businesses and locations, shared by the switcher and My business.
/// The selected id itself lives in `SessionStore`, where every request can reach it.
@Observable
@MainActor
final class LocationStore {
    /// What removing a location does to its loyalty card.
    enum LoyaltyCard {
        /// Its own card, or none: the card's customers are deleted with it.
        case own
        /// It uses another location's card, which stays.
        case borrowed
        /// Other locations use its card, so it can't be removed yet.
        case shared
    }

    private(set) var locations: [TapLocation] = []
    private(set) var businesses: [TapBusiness] = []
    private(set) var hasLoaded = false
    private(set) var isLoading = false
    private(set) var error: String?

    @ObservationIgnored private let api: APIClient
    @ObservationIgnored private var loadID = 0

    init(api: APIClient) {
        self.api = api
    }

    private var session: SessionStore { api.session }

    var current: TapLocation? { locations.first { $0.id == session.currentLocationId } }
    var groups: [BusinessGroup] { BusinessGroup.groups(locations, businesses: businesses) }
    var currentGroup: BusinessGroup? { groups.first { $0.locations.contains { $0.id == session.currentLocationId } } }

    /// `businesses`: also load those without a location. Guests have none to load.
    func load(businesses includeBusinesses: Bool = false) async {
        guard session.canLoadLocations else { return clear() }
        loadID += 1
        let (id, generation) = (loadID, session.generation)
        isLoading = true
        defer { if loadID == id { isLoading = false } }
        do {
            if includeBusinesses, session.hasTenant {
                // First: this gives older locations without a business their default one.
                let response: BusinessesResponse = try await api.get(APIRoutes.Businesses.list)
                guard session.generation == generation else { return }
                businesses = response.businesses ?? []
            }
            let loaded = try await api.fetchLocations()
            guard loadID == id else { return }
            locations = loaded
            hasLoaded = true
            error = nil
        } catch is CancellationError {
        } catch {
            guard loadID == id, !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }

    func clear() {
        loadID += 1
        locations = []
        businesses = []
        hasLoaded = false
        isLoading = false
        error = nil
    }

    // MARK: Changes (each reloads, so every screen shows the result)

    func rename(businessId: String, to name: String) async throws {
        try await api.send(APIRoutes.Businesses.detail(businessId), method: .put, body: BusinessRenameBody(name: name))
        await load(businesses: true)
    }

    func update(_ location: TapLocation, with body: LocationUpdateBody) async throws {
        try await api.send(APIRoutes.Locations.detail(location.id), method: .put, body: body)
        await load()
    }

    /// Returns the new location's id.
    func addLocation(_ body: LocationCreateBody) async throws -> String {
        let created: CreatedLocation = try await api.post(APIRoutes.Locations.list, body: body)
        await load()
        return created.locationId
    }

    /// The server gives a new business a first location but doesn't say which, so look it up.
    func addBusiness(_ body: BusinessCreateBody) async throws -> String? {
        let created: CreatedBusiness = try await api.post(APIRoutes.Businesses.list, body: body)
        await load(businesses: true)
        return locations.first { $0.businessId == created.business.id }?.id
    }

    func loyaltyCard(of location: TapLocation) async throws -> LoyaltyCard {
        let response: LoyaltySchemes = try await api.get(APIRoutes.Loyalty.schemes)
        for scheme in response.schemes where scheme.assignedLocations.contains(where: { $0.id == location.id }) {
            if scheme.locationId != location.id { return .borrowed }
            if scheme.assignedLocations.count > 1 { return .shared }
        }
        return .own
    }

    func remove(_ location: TapLocation) async throws {
        try await api.send(APIRoutes.Locations.detail(location.id), method: .delete)
        // Don't depend on the reload to leave a location that no longer exists.
        locations.removeAll { $0.id == location.id }
        if session.currentLocationId == location.id { session.setCurrentLocation(locations.first?.id) }
        await load()
    }
}
