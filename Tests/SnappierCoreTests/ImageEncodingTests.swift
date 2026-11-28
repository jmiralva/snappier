import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import SnappierCore

private func dpi(_ data: Data) throws -> Double {
    let src = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    let props = try #require(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
    return try #require(props[kCGImagePropertyDPIWidth] as? Double)
}

@Test func retinaPNGHas144DPIAndFullPixels() throws {
    let data = try #require(ImageEncoding.png(from: makeImage(width: 4, height: 2), scale: 2))
    #expect(abs(try dpi(data) - 144) < 0.1)
    #expect(CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(data as CFData, nil)!, 0, nil)?.width == 4)
}

@Test func nonRetinaPNGHas72DPI() throws {
    let data = try #require(ImageEncoding.png(from: makeImage(width: 4, height: 2), scale: 1))
    #expect(abs(try dpi(data) - 72) < 0.1)
}

@Test(arguments: [0, -1, CGFloat.nan, CGFloat.infinity])
func invalidScaleReturnsNil(scale: CGFloat) {
    #expect(ImageEncoding.png(from: makeImage(width: 4, height: 2), scale: scale) == nil)
}

@Test func cropKeepsScaleAndClampsToImage() throws {
    let captured = CapturedImage(image: makeImage(width: 4, height: 2), scale: 2, capturedAt: date("2026-11-27T16:45:03Z"))
    let cropped = try #require(captured.cropped(toPixels: CGRect(x: 3, y: 0, width: 5, height: 5)))
    #expect(cropped.image.width == 1 && cropped.image.height == 2 && cropped.scale == 2)
    #expect(captured.cropped(toPixels: CGRect(x: 10, y: 10, width: 2, height: 2)) == nil)
}
