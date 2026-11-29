import CoreGraphics
import CoreText
import Foundation

/// Draws Annotations with Core Graphics. The Editor canvas and the Rendered
/// image share this code, so what you see is exactly what gets saved.
///
/// Every function expects a context whose user space is image pixels with a
/// top-left origin (y grows downward).
public enum AnnotationRenderer {
    /// Flattens `annotations` onto `original`. The result keeps the Original's
    /// pixel size and color space. Returns nil if no bitmap context could be made.
    /// With `crop`, the result is cut to that rectangle (image pixels).
    public static func render(original: CGImage, annotations: [Annotation], scale: CGFloat, crop: CGRect? = nil) -> CGImage? {
        let width = original.width
        let height = original.height
        let space = bitmapColorSpace(for: original)
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(original, in: CGRect(x: 0, y: 0, width: width, height: height))
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)
        draw(annotations, in: ctx, scale: scale, original: original)
        guard let full = ctx.makeImage() else { return nil }
        guard let crop else { return full }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let clamped = crop.integral.intersection(bounds)
        guard !clamped.isNull, clamped.width >= 1, clamped.height >= 1 else { return full }
        return full.cropping(to: clamped)
    }

    /// The Original's color space when an 8-bit RGB bitmap can use it, else sRGB.
    static func bitmapColorSpace(for image: CGImage) -> CGColorSpace {
        if let space = image.colorSpace, space.model == .rgb, space.supportsOutput {
            return space
        }
        return CGColorSpace(name: CGColorSpace.sRGB)!
    }

    /// Draws in order. Markers are numbered 1, 2, 3… in the order they appear,
    /// so removing one renumbers the rest. Blurs pixelate `original`.
    public static func draw(_ annotations: [Annotation], in ctx: CGContext, scale: CGFloat, original: CGImage?) {
        let numbers = markerNumbers(annotations)
        for annotation in annotations {
            draw(annotation, in: ctx, scale: scale, original: original, markerNumber: numbers[annotation.id] ?? 1)
        }
    }

    /// Each Marker's number, by id.
    public static func markerNumbers(_ annotations: [Annotation]) -> [UUID: Int] {
        var numbers: [UUID: Int] = [:]
        var next = 1
        for annotation in annotations where annotation.isMarker {
            numbers[annotation.id] = next
            next += 1
        }
        return numbers
    }

    public static func draw(_ annotation: Annotation, in ctx: CGContext, scale: CGFloat, original: CGImage?, markerNumber: Int = 1) {
        let lineWidth = annotation.width.points * scale
        let color = annotation.color.cgColor()
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(color)
        ctx.setFillColor(color)
        ctx.setLineWidth(lineWidth)

        switch annotation.shape {
        case .rectangle(let rect):
            ctx.setLineJoin(.miter)
            ctx.stroke(rect)
        case .arrow(let from, let to):
            let head = arrowHead(from: from, to: to, lineWidth: lineWidth)
            ctx.move(to: from)
            ctx.addLine(to: head.base)
            ctx.strokePath()
            ctx.move(to: head.tip)
            ctx.addLine(to: head.left)
            ctx.addLine(to: head.right)
            ctx.closePath()
            ctx.fillPath()
        case .pen(let points):
            guard let first = points.first else { return }
            ctx.move(to: first)
            for point in points.dropFirst() {
                ctx.addLine(to: point)
            }
            ctx.strokePath()
        case .text(let origin, let string):
            drawText(string, at: origin, color: annotation.color, size: annotation.width.textPoints * scale, in: ctx)
        case .highlight(let rect):
            // Multiply, like a marker pen: text under it stays dark and readable.
            ctx.setBlendMode(.multiply)
            ctx.setFillColor(annotation.color.cgColor(alpha: annotation.color == .black ? 0.35 : 0.55))
            ctx.fill(rect.standardized)
        case .marker(let center):
            drawMarker(number: markerNumber, at: center, color: annotation.color, radius: annotation.width.markerRadiusPoints * scale, in: ctx)
        case .blur(let rect):
            if let original { pixelate(original, in: rect.standardized, scale: scale, ctx: ctx) }
        }
    }

    // MARK: Markers

    public static func drawMarker(number: Int, at center: CGPoint, color: AnnotationColor, radius: CGFloat, in ctx: CGContext) {
        let circle = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        ctx.setFillColor(color.cgColor())
        ctx.fillEllipse(in: circle)
        // A thin white ring keeps it visible on any background.
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.9))
        ctx.setLineWidth(max(radius * 0.1, 1))
        ctx.strokeEllipse(in: circle.insetBy(dx: radius * 0.05, dy: radius * 0.05))

        let label = String(number)
        let size = radius * (label.count > 1 ? 1.0 : 1.2)
        let font = font(size: size)
        let textColor = color == .yellow ? CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1) : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        let line = CTLineCreateWithAttributedString(attributed(label, font: font, color: textColor))
        // The glyphs' ink, in y-up text space and independent of the context,
        // so digits sit optically centered rather than by their line box.
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = CGPoint(x: center.x - ink.midX, y: center.y + ink.midY)
        ctx.setTextDrawingMode(.fill)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    // MARK: Blur

    /// Pixel block size for a Blur: heavy enough that text can't be read.
    public static func blurBlockSize(for rect: CGRect, scale: CGFloat) -> CGFloat {
        max(10 * scale, min(rect.width, rect.height) / 6)
    }

    /// Draws `rect` of `original` as big blocks of averaged color.
    static func pixelate(_ original: CGImage, in rect: CGRect, scale: CGFloat, ctx: CGContext) {
        let bounds = CGRect(x: 0, y: 0, width: original.width, height: original.height)
        let area = rect.integral.intersection(bounds)
        guard !area.isNull, area.width >= 1, area.height >= 1,
              let piece = original.cropping(to: area) else { return }
        let block = blurBlockSize(for: area, scale: scale)
        let smallWidth = max(1, Int((area.width / block).rounded(.up)))
        let smallHeight = max(1, Int((area.height / block).rounded(.up)))
        guard let small = CGContext(
            data: nil, width: smallWidth, height: smallHeight, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        small.interpolationQuality = .high
        small.draw(piece, in: CGRect(x: 0, y: 0, width: smallWidth, height: smallHeight))
        guard let blocks = small.makeImage() else { return }
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.clip(to: area)
        // The context is flipped; flip the image back upright inside `area`.
        ctx.translateBy(x: area.minX, y: area.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(blocks, in: CGRect(x: 0, y: 0, width: area.width, height: area.height))
        ctx.restoreGState()
    }

    /// The filled triangle at the end of an arrow, and where the shaft stops.
    public static func arrowHead(from: CGPoint, to: CGPoint, lineWidth: CGFloat)
        -> (tip: CGPoint, left: CGPoint, right: CGPoint, base: CGPoint)
    {
        let length = max(hypot(to.x - from.x, to.y - from.y), 0.001)
        let headLength = min(lineWidth * 3 + 10, length)
        let halfWidth = headLength * 0.6
        let ux = (to.x - from.x) / length
        let uy = (to.y - from.y) / length
        let base = CGPoint(x: to.x - ux * headLength, y: to.y - uy * headLength)
        let left = CGPoint(x: base.x - uy * halfWidth, y: base.y + ux * halfWidth)
        let right = CGPoint(x: base.x + uy * halfWidth, y: base.y - ux * halfWidth)
        // Stop the shaft inside the head so its round cap doesn't poke out.
        let shaftEnd = CGPoint(x: base.x + ux * headLength * 0.3, y: base.y + uy * headLength * 0.3)
        return (to, left, right, shaftEnd)
    }

    // MARK: Text

    public static func font(size: CGFloat) -> CTFont {
        CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)
            ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
    }

    /// Lines of a text Annotation, at least one even for an empty string.
    static func lines(of string: String) -> [String] {
        let parts = string.components(separatedBy: "\n")
        return parts.isEmpty ? [""] : parts
    }

    /// The text's bounding box in pixels, top-left at `origin`.
    public static func textBounds(_ string: String, at origin: CGPoint, size: CGFloat) -> CGRect {
        let font = font(size: size)
        let lineHeight = lineHeight(for: font)
        var width: CGFloat = 0
        let lines = lines(of: string)
        for line in lines {
            let ctLine = CTLineCreateWithAttributedString(attributed(line, font: font, color: nil))
            width = max(width, CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil)))
        }
        let outline = outlineWidth(for: size)
        return CGRect(x: origin.x, y: origin.y, width: max(width, size * 0.3), height: lineHeight * CGFloat(lines.count))
            .insetBy(dx: -outline, dy: -outline)
    }

    static func lineHeight(for font: CTFont) -> CGFloat {
        (CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)).rounded(.up)
    }

    static func outlineWidth(for size: CGFloat) -> CGFloat { max(size * 0.09, 1) }

    static func attributed(_ string: String, font: CTFont, color: CGColor?) -> CFAttributedString {
        var attributes: [CFString: Any] = [kCTFontAttributeName: font]
        if let color { attributes[kCTForegroundColorAttributeName] = color }
        return CFAttributedStringCreate(nil, string as CFString, attributes as CFDictionary)
    }

    static func drawText(_ string: String, at origin: CGPoint, color: AnnotationColor, size: CGFloat, in ctx: CGContext) {
        let font = font(size: size)
        let ascent = CTFontGetAscent(font)
        let lineHeight = lineHeight(for: font)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // The context is flipped; flip glyphs back upright.
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for (index, line) in lines(of: string).enumerated() where !line.isEmpty {
            let baseline = CGPoint(x: origin.x, y: origin.y + ascent + lineHeight * CGFloat(index))
            // Outline first, then the fill on top, so the outline only shows outside the glyphs.
            let outlined = CTLineCreateWithAttributedString(attributed(line, font: font, color: color.contrastingOutline))
            ctx.setTextDrawingMode(.stroke)
            ctx.setLineWidth(outlineWidth(for: size) * 2)
            ctx.setLineJoin(.round)
            ctx.setStrokeColor(color.contrastingOutline)
            ctx.textPosition = baseline
            CTLineDraw(outlined, ctx)
            let filled = CTLineCreateWithAttributedString(attributed(line, font: font, color: color.cgColor()))
            ctx.setTextDrawingMode(.fill)
            ctx.textPosition = baseline
            CTLineDraw(filled, ctx)
        }
    }
}
