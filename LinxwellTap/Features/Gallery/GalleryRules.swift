import Foundation

/// What a person can do to a photo. Raw values are the server's action names (`delete` is a DELETE).
enum GalleryAction: String, Identifiable {
    case approve, reject, hide, first, delete
    var id: String { rawValue }

    /// Same choices as the web page: a waiting photo is rejected first, then it can be deleted.
    static func allowed(for photo: GalleryPhoto) -> [GalleryAction] {
        switch photo.status {
        case "pending": [.approve, .reject]
        case "approved": [.first, .hide, .delete]
        case "hidden", "rejected": [.approve, .delete]
        default: [] // a status this version doesn't know
        }
    }

    func needsConfirmation(for photo: GalleryPhoto) -> Bool {
        self == .delete || (self == .approve && photo.isUnsafe)
    }
}

enum GalleryRules {
    /// Text fields sent with an uploaded photo. The server reads `yes`; anything else is a no.
    static func uploadFields(locationId: String, consent: Bool, social: Bool, itemId: String?) -> [String: String] {
        var fields = ["locationId": locationId]
        if consent { fields["consent"] = "yes" }
        if social { fields["social"] = "yes" }
        if let itemId { fields["itemId"] = itemId }
        return fields
    }

    /// Services to choose from. One that has since been renamed or removed still shows.
    static func itemOptions(for photo: GalleryPhoto, items: [GalleryItem]) -> [GalleryItem] {
        guard let id = photo.itemId, !items.contains(where: { $0.id == id }) else { return items }
        return [GalleryItem(id: id, name: photo.itemName ?? GalleryText.photo)] + items
    }

    /// Photos dealt into columns, each going to the shortest one, so the salon's order reads from the top.
    static func columns(_ photos: [GalleryPhoto], count: Int) -> [[GalleryPhoto]] {
        var columns = Array(repeating: [GalleryPhoto](), count: max(count, 1))
        var heights = Array(repeating: 0.0, count: columns.count)
        for photo in photos {
            let shortest = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            columns[shortest].append(photo)
            heights[shortest] += 1 / gridAspectRatio(photo) + 0.4 // plus the caption
        }
        return columns
    }

    /// The photo's own shape, except for extreme panoramas and strips.
    static func gridAspectRatio(_ photo: GalleryPhoto) -> Double {
        min(max(photo.aspectRatio, 0.5), 2)
    }

    /// The server's error code (`{ "error": "<code>" }`), if there was one.
    static func errorCode(_ error: Error) -> String? {
        guard case APIError.httpError(_, _, let message) = error else { return nil }
        return message
    }

    static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    /// The request left but no answer came back, so the server may have done the work.
    static func mayHaveArrived(_ error: Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        return code == .timedOut || code == .networkConnectionLost
    }
}
