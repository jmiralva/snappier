import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import SnappierCore

private func makeImage(width: Int, height: Int) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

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
