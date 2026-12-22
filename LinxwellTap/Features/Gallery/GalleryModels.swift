import Foundation

// Responses of `/api/gallery*` (web repo: `lib/gallery/manage.ts`, `access.ts`, `service.ts`).
// Only what the app shows, and optional wherever possible, so server additions never break it.

/// A gallery the signed-in person can manage, from `/api/gallery/places`.
struct GalleryPlace: Decodable, Hashable, Identifiable {
    let locationId: String
    var name: String?
    var businessName: String?
    var role: String?

    var id: String { locationId }
    var title: String { name?.nilIfBlank ?? businessName?.nilIfBlank ?? GalleryText.title }
    /// The business, when it adds something to the name.
    var subtitle: String? {
        guard let business = businessName?.nilIfBlank, business != title else { return nil }
        return business
    }
}

struct GalleryPlaces: Decodable {
    var places: [GalleryPlace]
}

enum GalleryTab: String, CaseIterable, Identifiable {
    case waiting, live, hidden
    var id: String { rawValue }
}

struct GalleryCheck: Decodable, Hashable {
    var result: String?
    var reasons: [String]?
}

struct GalleryPhoto: Decodable, Hashable, Identifiable {
    let id: String
    var source: String?
    var status: String?
    var width: Double?
    var height: Double?
    /// Links last an hour: never store them.
    var url: String?
    var thumbUrl: String?
    var itemId: String?
    var itemName: String?
    var creditHandle: String?
    var socialAllowed: Bool?
    var likes: Int?
    var autoApproved: Bool?
    /// nil while a client's photo is still being checked, and for the business's own photos.
    var check: GalleryCheck?
    var createdAt: String?

    var isFromClient: Bool { source == "client" }
    var isWaiting: Bool { status == "pending" }
    var isLive: Bool { status == "approved" }
    var isUnsafe: Bool { check?.result == "unsafe" }
    /// Width ÷ height; square when the size is missing.
    var aspectRatio: Double {
        guard let width, let height, width > 0, height > 0 else { return 1 }
        return width / height
    }
}

struct GalleryItem: Decodable, Hashable, Identifiable {
    let id: String
    let name: String
}

struct GalleryCounts: Decodable, Hashable {
    var waiting: Int?
    var live: Int?
    var hidden: Int?

    subscript(tab: GalleryTab) -> Int {
        switch tab {
        case .waiting: waiting ?? 0
        case .live: live ?? 0
        case .hidden: hidden ?? 0
        }
    }
}

struct GallerySettings: Decodable, Hashable {
    var enabled: Bool?
    var clientUploadsEnabled: Bool?
    var autoApprove: Bool?

    subscript(key: GallerySwitch) -> Bool {
        get {
            switch key {
            case .enabled: enabled ?? false
            case .clientUploadsEnabled: clientUploadsEnabled ?? false
            case .autoApprove: autoApprove ?? true
            }
        }
        set {
            switch key {
            case .enabled: enabled = newValue
            case .clientUploadsEnabled: clientUploadsEnabled = newValue
            case .autoApprove: autoApprove = newValue
            }
        }
    }
}

/// The owner's switches; raw values are the server's field names.
enum GallerySwitch: String, CaseIterable, Identifiable {
    case enabled, clientUploadsEnabled, autoApprove
    var id: String { rawValue }
}

/// `GET /api/gallery`
struct GalleryPage: Decodable {
    var photos: [GalleryPhoto]
    var counts: GalleryCounts
    var settings: GallerySettings?
    var items: [GalleryItem]?
    var role: String?
    var minLive: Int?

    var isOwner: Bool { role == "owner" }
}

struct GallerySettingsReply: Decodable {
    var settings: GallerySettings
}

/// `POST /api/gallery`
struct GalleryUploadReply: Decodable {
    var live: Bool?
    var warnings: [String]?
}

// MARK: - Request bodies

struct GalleryActionBody: Encodable {
    let locationId: String
    let action: String
}

/// `itemId` is sent as `null` to unlink: the server refuses a body without it.
struct GalleryItemBody: Encodable {
    let locationId: String
    let itemId: String?

    private enum CodingKeys: String, CodingKey { case locationId, action, itemId }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(locationId, forKey: .locationId)
        try container.encode("item", forKey: .action)
        try container.encode(itemId, forKey: .itemId)
    }
}

/// Only the switch that changed is sent (nil optionals are left out).
struct GallerySettingsBody: Encodable {
    let locationId: String
    private var enabled: Bool?
    private var clientUploadsEnabled: Bool?
    private var autoApprove: Bool?

    init(locationId: String, change key: GallerySwitch, to value: Bool) {
        self.locationId = locationId
        switch key {
        case .enabled: enabled = value
        case .clientUploadsEnabled: clientUploadsEnabled = value
        case .autoApprove: autoApprove = value
        }
    }
}
