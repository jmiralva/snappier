import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A captured screenshot plus the display scale it was captured at.
/// `@unchecked Sendable` because `CGImage` is immutable.
public struct CapturedImage: @unchecked Sendable {
    public let image: CGImage
    public let scale: CGFloat
    public let capturedAt: Date

    public init(image: CGImage, scale: CGFloat, capturedAt: Date) {
        self.image = image
        self.scale = scale
        self.capturedAt = capturedAt
    }

    /// Crops to `rect` in image pixels (top-left origin), clamped to the image bounds.
    /// Keeps `scale` and `capturedAt`. Returns nil if the clamped rect is empty.
    public func cropped(toPixels rect: CGRect) -> CapturedImage? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let clamped = rect.intersection(bounds)
        guard !clamped.isNull, !clamped.isEmpty else { return nil }
        guard let cropped = image.cropping(to: clamped.integral) else { return nil }
        return CapturedImage(image: cropped, scale: scale, capturedAt: capturedAt)
    }
}

public enum ImageEncoding {
    /// Encodes `image` as PNG at full pixel size, tagging DPI as `72 * scale`
    /// so Retina captures report their point size correctly. The image's own
    /// color space is preserved. Returns nil if `scale` is not a positive finite number.
    public static func png(from image: CGImage, scale: CGFloat) -> Data? {
        guard scale.isFinite, scale > 0 else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil
        ) else { return nil }
        let dpi = 72.0 * Double(scale)
        let properties: [CFString: Any] = [
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi,
        ]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
