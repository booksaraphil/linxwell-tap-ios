import ImageIO
import UIKit

/// Makes a chosen photo ready to send: upright, at most 2000 px on the long side, JPEG, under 4 MB.
/// Redrawing it also drops the location and camera details. HEIC is never sent.
nonisolated enum GalleryPhotoPrep {
    static let maxEdge = 2000
    /// Below the server's 4 MiB limit.
    static let maxBytes = 4_000_000

    /// Settings to try in turn until the file is small enough.
    static let attempts: [(edge: Int, quality: Double)] = [
        (maxEdge, 0.88), (maxEdge, 0.75), (maxEdge, 0.6), (1600, 0.7), (1200, 0.7),
    ]

    /// Nil when the data isn't a photo iOS can read.
    static func jpeg(from data: Data) -> Data? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options) else { return nil }
        for attempt in attempts {
            guard let image = scaled(source, maxEdge: attempt.edge) else { return nil }
            if let jpeg = image.jpegData(compressionQuality: attempt.quality), jpeg.count < maxBytes { return jpeg }
        }
        return nil
    }

    /// Away from the main thread: a 48-megapixel photo takes a moment.
    static func prepare(_ data: Data) async -> Data? {
        await Task.detached(priority: .userInitiated) { jpeg(from: data) }.value
    }

    static func prepare(_ image: UIImage) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            image.jpegData(compressionQuality: 0.95).flatMap { jpeg(from: $0) }
        }.value
    }

    /// Decodes straight to the smaller size, so the full photo is never held in memory.
    private static func scaled(_ source: CGImageSource, maxEdge: Int) -> UIImage? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, // the right way up
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }

        let size = CGSize(width: image.width, height: image.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard // sRGB, as browsers expect
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill() // behind see-through PNGs
            context.fill(CGRect(origin: .zero, size: size))
            UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
