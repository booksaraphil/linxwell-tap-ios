import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import LinxwellTapApp

struct GalleryPhotoPrepTests {
    /// Random dots: the hardest picture to make small.
    private func photo(_ width: Int, _ height: Int, type: UTType, orientation: Int = 1) throws -> Data {
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                             space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        arc4random_buf(context.data, width * height * 4)
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 51.5, kCGImagePropertyGPSLatitudeRef: "N"],
        ] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    private func properties(_ data: Data) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    private func size(_ data: Data) throws -> [Int] {
        let found = try properties(data)
        return [try #require(found[kCGImagePropertyPixelWidth] as? Int), try #require(found[kCGImagePropertyPixelHeight] as? Int)]
    }

    @Test func largeSidewaysHEIC() throws {
        let heic = try photo(4032, 3024, type: .heic, orientation: 6)
        #expect(try properties(heic)[kCGImagePropertyGPSDictionary] != nil)
        let jpeg = try #require(GalleryPhotoPrep.jpeg(from: heic))
        #expect(jpeg.starts(with: [0xFF, 0xD8, 0xFF]))
        #expect(jpeg.count < GalleryPhotoPrep.maxBytes)
        #expect(try size(jpeg) == [1500, 2000]) // upright
        #expect(try properties(jpeg)[kCGImagePropertyGPSDictionary] == nil)
    }

    @Test func hardToShrinkPhotoStaysUnderTheLimit() throws {
        let jpeg = try #require(GalleryPhotoPrep.jpeg(from: photo(2000, 2000, type: .png)))
        #expect(jpeg.count < GalleryPhotoPrep.maxBytes)
        #expect(try size(jpeg).max()! <= GalleryPhotoPrep.maxEdge)
    }

    @Test func smallPhotoIsNotEnlarged() throws {
        #expect(try size(#require(GalleryPhotoPrep.jpeg(from: photo(800, 600, type: .png)))) == [800, 600])
    }

    @Test(arguments: [Data(), Data("not a photo".utf8)])
    func unreadableFileIsRefused(data: Data) {
        #expect(GalleryPhotoPrep.jpeg(from: data) == nil)
    }
}
