#if DEBUG
import SwiftUI

/// Sample answers in the shape of the web repo's `/api/gallery` routes, for previews.
/// Changes stay in memory: nothing here reaches a server.
@MainActor
final class SampleGalleryBackend: GalleryBackend {
    var role = "owner"
    var severalPlaces = false
    var isEmpty = false
    /// Makes every change fail with this code.
    var failsWith: String?
    /// Makes the list fail with this code.
    var listFailsWith: String?

    private var photos: [[String: Any]]
    private var settings: [String: Any] = ["enabled": true, "clientUploadsEnabled": true, "autoApprove": true]

    init(role: String = "owner", severalPlaces: Bool = false, isEmpty: Bool = false,
         failsWith: String? = nil, listFailsWith: String? = nil) {
        self.role = role
        self.severalPlaces = severalPlaces
        self.isEmpty = isEmpty
        self.failsWith = failsWith
        self.listFailsWith = listFailsWith
        photos = isEmpty ? [] : Self.samplePhotos
    }

    func places() async throws -> [GalleryPlace] {
        let first = #"{"locationId":"loc-1","name":"High Street","businessName":"Polished Nails","role":"\#(role)"}"#
        let second = #"{"locationId":"loc-2","name":"Station Road","businessName":"Polished Nails","role":"manager"}"#
        let reply: GalleryPlaces = try Self.decode(Data(#"{"places":[\#(severalPlaces ? "\(first),\(second)" : first)]}"#.utf8))
        return reply.places
    }

    func page(locationId: String, tab: GalleryTab) async throws -> GalleryPage {
        try fail(listFailsWith)
        let statuses: [GalleryTab: [String]] = [.waiting: ["pending"], .live: ["approved"], .hidden: ["hidden", "rejected"]]
        func inTab(_ tab: GalleryTab) -> [[String: Any]] {
            photos.filter { statuses[tab, default: []].contains($0["status"] as? String ?? "") }
        }
        return try Self.decode(JSONSerialization.data(withJSONObject: [
            "photos": inTab(tab),
            "counts": Dictionary(uniqueKeysWithValues: GalleryTab.allCases.map { ($0.rawValue, inTab($0).count) }),
            "settings": settings,
            "items": Self.items,
            "role": role,
            "minLive": 6,
        ] as [String: Any]))
    }

    func perform(_ action: GalleryAction, photoId: String, locationId: String) async throws {
        try fail(failsWith)
        guard let index = photos.firstIndex(where: { $0["id"] as? String == photoId }) else { return }
        switch action {
        case .approve: photos[index]["status"] = "approved"
        case .reject: photos[index]["status"] = "rejected"
        case .hide: photos[index]["status"] = "hidden"
        case .first: photos.insert(photos.remove(at: index), at: 0)
        case .delete: photos.remove(at: index)
        }
    }

    func setItem(_ itemId: String?, photoId: String, locationId: String) async throws {
        try fail(failsWith)
        guard let index = photos.firstIndex(where: { $0["id"] as? String == photoId }) else { return }
        photos[index]["itemId"] = itemId ?? NSNull()
        photos[index]["itemName"] = Self.items.first { $0["id"] == itemId }?["name"] ?? NSNull()
    }

    func change(_ key: GallerySwitch, to value: Bool, locationId: String) async throws -> GallerySettings {
        try fail(failsWith)
        settings[key.rawValue] = value
        return try Self.decode(JSONSerialization.data(withJSONObject: settings))
    }

    func upload(_ jpeg: Data, fields: [String: String]) async throws -> GalleryUploadReply {
        try fail(failsWith)
        return try Self.decode(Data(#"{"id":"new","live":true,"warnings":["dark"]}"#.utf8))
    }

    // MARK: Data

    private func fail(_ code: String?) throws {
        if let code { throw APIError.httpError(status: 409, path: "/api/gallery", message: code) }
    }

    /// Same key handling as `APIClient`.
    private static func decode<T: Decodable>(_ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: data)
    }

    private static let items = [["id": "svc-1", "name": "Gel manicure"], ["id": "svc-2", "name": "Nail art"], ["id": "svc-3", "name": "Pedicure"]]

    private static let samplePhotos: [[String: Any]] = [
        photo(1, "pending", check: nil),
        photo(2, "pending", check: ("clear", []), size: (1500, 2000), item: 0, handle: "maya.nails", social: true),
        photo(3, "pending", check: ("unsure", ["too_dark_or_blurry", "business_name_or_advert"]), size: (2000, 1200)),
        photo(4, "pending", check: ("unsafe", ["nudity_or_sexual", "may_be_under_18"]), size: (1600, 2000)),
        photo(5, "pending", check: ("failed", ["refused"]), size: (2000, 2000)),
        photo(6, "pending", check: ("unsure", ["a_reason_added_later"]), size: (2000, 1500)),
        photo(7, "pending", source: "business", check: nil, size: (1500, 2000), item: 1),
        photo(8, "approved", check: ("clear", []), size: (1500, 2000), item: 1, handle: "jo_k", social: true, likes: 12, auto: true),
        photo(9, "approved", source: "business", check: nil, size: (2000, 1500), item: 0, likes: 3),
        photo(10, "approved", check: ("unsure", ["more_than_one_person"]), size: (2000, 2000), likes: 1),
        photo(11, "approved", source: "business", check: nil, size: (1200, 2000), social: true),
        photo(12, "hidden", check: ("clear", []), size: (2000, 1500), item: 2, likes: 4),
        photo(13, "rejected", check: ("unsafe", ["violence_or_injury"]), size: (1500, 2000)),
    ]

    private static func photo(
        _ number: Int, _ status: String, source: String = "client", check: (String, [String])?,
        size: (Int, Int) = (1500, 2000), item: Int? = nil, handle: String? = nil,
        social: Bool = false, likes: Int = 0, auto: Bool = false
    ) -> [String: Any] {
        let link = picture(number, width: size.0 / 4, height: size.1 / 4)
        return [
            "id": "photo-\(number)", "source": source, "status": status, "width": size.0, "height": size.1,
            "url": link, "thumbUrl": link,
            "itemId": item.flatMap { items[$0]["id"] } ?? NSNull(), "itemName": item.flatMap { items[$0]["name"] } ?? NSNull(),
            "creditHandle": handle ?? NSNull(), "socialAllowed": social, "likes": likes, "autoApproved": auto,
            "check": check.map { ["result": $0.0, "reasons": $0.1] as [String: Any] } ?? NSNull(),
            "createdAt": "2026-12-\(String(format: "%02d", 22 - number))T10:15:00.123456+00:00",
        ]
    }

    /// A drawn stand-in for a photo, as a file link.
    private static func picture(_ number: Int, width: Int, height: Int) -> String {
        let size = CGSize(width: width, height: height)
        let file = FileManager.default.temporaryDirectory.appending(path: "gallery-sample-\(number).jpg")
        let data = UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.8) { context in
            UIColor(hue: Double(number) / 13, saturation: 0.45, brightness: 0.9, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill()
            for finger in 0..<4 {
                let nail = CGRect(x: size.width * (0.14 + 0.19 * Double(finger)), y: size.height * 0.3,
                                  width: size.width * 0.14, height: size.height * 0.4)
                context.cgContext.fillEllipse(in: nail)
            }
        }
        try? data.write(to: file)
        return file.absoluteString
    }
}

/// The gallery in a navigation stack, on sample data.
struct GallerySampleScreen: View {
    @State private var store: GalleryStore
    private let tab: GalleryTab

    init(_ backend: SampleGalleryBackend, tab: GalleryTab = .waiting) {
        _store = State(initialValue: GalleryStore(backend: backend))
        self.tab = tab
    }

    var body: some View {
        NavigationStack { GalleryView() }
            .environment(store)
            .task {
                await store.loadPlaces(isSignedIn: true, generation: 0)
                store.select(tab)
            }
    }
}

#Preview("Waiting: every check result") { GallerySampleScreen(SampleGalleryBackend()) }
#Preview("Live, owner") { GallerySampleScreen(SampleGalleryBackend(), tab: .live) }
#Preview("Live, manager") { GallerySampleScreen(SampleGalleryBackend(role: "manager"), tab: .live) }
#Preview("Hidden, unsafe blurred") { GallerySampleScreen(SampleGalleryBackend(), tab: .hidden) }
#Preview("Empty") { GallerySampleScreen(SampleGalleryBackend(isEmpty: true), tab: .live) }
#Preview("Several locations") { GallerySampleScreen(SampleGalleryBackend(severalPlaces: true)) }
#Preview("Changes fail: unpaid") { GallerySampleScreen(SampleGalleryBackend(failsWith: "tap_not_live")) }
#Preview("Changes fail: unknown code") { GallerySampleScreen(SampleGalleryBackend(failsWith: "code_added_later")) }
#Preview("List fails") { GallerySampleScreen(SampleGalleryBackend(listFailsWith: "not_found")) }
#endif
