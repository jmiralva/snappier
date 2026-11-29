import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Reads the text in a Screenshot with Vision, entirely on this Mac.
public enum TextRecognition {
    /// The recognized text, one line per detected line in reading order, or
    /// an empty string when there is none.
    ///
    /// `scale` is the image's pixels per point. Text from a 1x display is
    /// small in pixels, so it is enlarged 2x first, which reads far better.
    @concurrent
    public static func text(in image: CGImage, scale: CGFloat = 2) async throws -> String {
        let image = scale < 2 ? (enlarged(image, by: 2) ?? image) : image
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let observations = try await request.perform(on: image)
        return lines(from: observations.map { ($0.topCandidates(1).first?.string ?? "", $0.boundingBox.cgRect) })
    }

    /// Text in the image file at `url`, or nil if it can't be read as an image.
    /// The scale comes from the file's DPI (144 DPI is 2x).
    @concurrent
    public static func text(inImageAt url: URL) async throws -> String? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let dpi = properties?[kCGImagePropertyDPIWidth] as? Double ?? 72
        return try await text(in: image, scale: max(1, (dpi / 72).rounded()))
    }

    /// The image redrawn `factor` times larger with smooth interpolation.
    static func enlarged(_ image: CGImage, by factor: Int) -> CGImage? {
        let width = image.width * factor, height = image.height * factor
        // Vision copes with large images, but keep memory sane for huge ones.
        guard width * height <= 60_000_000,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// Orders lines top to bottom, then left to right within a row, and joins
    /// them. Boxes are Vision's: normalized, with the origin at the bottom left.
    /// Two boxes are on the same row when their vertical centers are closer
    /// than half the shorter one's height.
    public static func lines(from observations: [(String, CGRect)]) -> String {
        let kept = observations
            .map { (text: $0.0.trimmingCharacters(in: .whitespacesAndNewlines), box: $0.1) }
            .filter { !$0.text.isEmpty }
        let sorted = kept.sorted { a, b in
            let tolerance = min(a.box.height, b.box.height) / 2
            if abs(a.box.midY - b.box.midY) > tolerance { return a.box.midY > b.box.midY }
            return a.box.minX < b.box.minX
        }
        return sorted.map(\.text).joined(separator: "\n")
    }
}
