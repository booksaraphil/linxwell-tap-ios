import Foundation

/// The gallery's server calls, so previews can run on sample data.
@MainActor
protocol GalleryBackend {
    func places() async throws -> [GalleryPlace]
    func page(locationId: String, tab: GalleryTab) async throws -> GalleryPage
    func perform(_ action: GalleryAction, photoId: String, locationId: String) async throws
    func setItem(_ itemId: String?, photoId: String, locationId: String) async throws
    func change(_ key: GallerySwitch, to value: Bool, locationId: String) async throws -> GallerySettings
    func upload(_ jpeg: Data, fields: [String: String]) async throws -> GalleryUploadReply
}

struct LiveGalleryBackend: GalleryBackend {
    let api: APIClient

    func places() async throws -> [GalleryPlace] {
        let reply: GalleryPlaces = try await api.get(APIRoutes.Gallery.places)
        return reply.places
    }

    func page(locationId: String, tab: GalleryTab) async throws -> GalleryPage {
        try await api.get(APIRoutes.Gallery.list(locationId: locationId, tab: tab.rawValue))
    }

    func perform(_ action: GalleryAction, photoId: String, locationId: String) async throws {
        if action == .delete {
            try await api.send(APIRoutes.Gallery.delete(photoId, locationId: locationId), method: .delete)
        } else {
            try await api.send(APIRoutes.Gallery.photo(photoId), method: .patch,
                               body: GalleryActionBody(locationId: locationId, action: action.rawValue))
        }
    }

    func setItem(_ itemId: String?, photoId: String, locationId: String) async throws {
        try await api.send(APIRoutes.Gallery.photo(photoId), method: .patch,
                           body: GalleryItemBody(locationId: locationId, itemId: itemId))
    }

    func change(_ key: GallerySwitch, to value: Bool, locationId: String) async throws -> GallerySettings {
        let reply: GallerySettingsReply = try await api.patch(
            APIRoutes.Gallery.settings, body: GallerySettingsBody(locationId: locationId, change: key, to: value))
        return reply.settings
    }

    func upload(_ jpeg: Data, fields: [String: String]) async throws -> GalleryUploadReply {
        try await api.upload(APIRoutes.Gallery.upload, fileData: jpeg, fileName: "photo.jpg",
                             mimeType: "image/jpeg", fields: fields)
    }
}
