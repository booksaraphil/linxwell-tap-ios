import SwiftUI

/// Location as returned by `/api/locations` — ports `ApiLocation` → `TapLocation` mapping.
struct TapLocation: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let email: String?
    let telephone: String?
    let addressLine1: String?
    let addressLine2: String?
    let city: String?
    let postcode: String?
    let country: String?
    let isPrimary: Bool?
    let businessId: String?
    let businessName: String?

    /// JSON uses `address_line1`, which `.convertFromSnakeCase` maps to `addressLine1`.
    var isCurrent: Bool { isPrimary ?? false }
    var countryOrDefault: String { country?.nilIfBlank ?? "United Kingdom" }

    var addressSummary: String {
        [addressLine1, addressLine2, city, postcode]
            .compactMap { $0?.nilIfBlank }
            .joined(separator: ", ")
    }
}

struct LocationsResponse: Decodable {
    let locations: [TapLocation]?
}

struct LocationResponse: Decodable {
    let location: TapLocation
}

/// API helpers for locations — ports `use-locations.ts`.
extension APIClient {
    func fetchLocations() async throws -> [TapLocation] {
        let response: LocationsResponse = try await get("/api/locations")
        return response.locations ?? []
    }

    /// PATCH `/api/locations/:id` switches the current location.
    func switchLocation(_ id: String) async throws {
        try await send("/api/locations/\(id)", method: .patch)
    }
}

/// Toolbar menu for switching the current location — ports `LocationSwitcher`.
///
/// Hidden unless the tenant has more than one location (RN `hasMultiple`).
/// Calls `onSwitched` so the host screen can refetch its data.
struct LocationSwitcherMenu: View {
    @Environment(APIClient.self) private var api
    @Environment(SessionStore.self) private var session
    @Environment(AppRouter.self) private var router
    var onSwitched: () async -> Void = {}

    @State private var locations: [TapLocation] = []
    @State private var switchingId: String?

    private var current: TapLocation? { locations.first(where: \.isCurrent) }

    /// Groups by business, matching the RN popover.
    private var groups: [(name: String, locations: [TapLocation])] {
        let grouped = Dictionary(grouping: locations) { $0.businessName ?? t("tapMobile.profile.myBusinessTitle") }
        return grouped.keys.sorted().map { ($0, grouped[$0] ?? []) }
    }

    var body: some View {
        Group {
            if locations.count > 1 {
                Menu {
                    Text(t("tapMobile.locationSwitcher.yourBusinesses"))
                    ForEach(groups, id: \.name) { group in
                        Section("\(group.name) · \(group.locations.count) \(t("tapMobile.locationSwitcher.locationsLabel"))") {
                            ForEach(group.locations) { location in
                                Button {
                                    Task { await select(location) }
                                } label: {
                                    if location.isCurrent {
                                        Label(location.name, systemImage: "checkmark")
                                    } else {
                                        Text(location.name)
                                    }
                                }
                                .disabled(switchingId != nil)
                            }
                        }
                    }
                    Divider()
                    Button {
                        router.openProfile(.addLocation)
                    } label: {
                        Label(t("tapMobile.locationSwitcher.addLocation"), systemImage: "plus")
                    }
                    Button {
                        router.openProfile(.locations)
                    } label: {
                        Label(t("tapMobile.locationSwitcher.myBusinesses"), systemImage: "building.2")
                    }
                } label: {
                    HStack(spacing: 4) {
                        if switchingId != nil { ProgressView().controlSize(.mini) }
                        Text(current?.name ?? "")
                            .lineLimit(1)
                        Image(systemName: "chevron.down").font(.caption2.bold())
                    }
                    .font(.subheadline.weight(.medium))
                }
                .accessibilityLabel("\(t("tapMobile.locationSwitcher.yourBusinesses")): \(current?.name ?? "")")
            }
        }
        .task(id: session.tenantId) { await load() }
    }

    private func load() async {
        guard session.hasTenant else { return }
        locations = (try? await api.fetchLocations()) ?? []
    }

    private func select(_ location: TapLocation) async {
        guard !location.isCurrent else { return }
        switchingId = location.id
        defer { switchingId = nil }
        do {
            try await api.switchLocation(location.id)
            await load()
            await onSwitched()
        } catch {
            print("[LocationSwitcher] Switch failed: \(error)")
        }
    }
}
