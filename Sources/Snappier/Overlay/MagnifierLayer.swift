import AppKit
import QuartzCore

/// Shows the frozen image's pixels around the cursor, each source pixel as a
/// 10 × 10 pt square, with the pixel under the hot spot outlined in violet.
final class MagnifierLayer: CALayer {
    /// Source pixels on each side of the sample. Odd, so one pixel is the center.
    static let sampleSide = 11
    static let pixelSize: CGFloat = 10
    static let side = CGFloat(sampleSide) * pixelSize

    private static let cornerRadius: CGFloat = 8
    private static let borderWidth: CGFloat = 1
    private static let centerOutlineWidth: CGFloat = 1

    private let pixelsLayer = CALayer()
    private let centerOutlineLayer = CALayer()
    /// The sample rect currently shown, in image pixels (top-left origin).
    private var shownSample: CGRect?

    init(scale: CGFloat) {
        super.init()
        bounds = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        anchorPoint = .zero
        contentsScale = scale
        cornerRadius = Self.cornerRadius
        masksToBounds = true
        // A layer's border is composited above its sublayers.
        borderWidth = Self.borderWidth
        borderColor = NSColor.white.cgColor
        backgroundColor = NSColor.black.cgColor

        pixelsLayer.frame = bounds
        pixelsLayer.contentsGravity = .resize
        pixelsLayer.magnificationFilter = .nearest
        pixelsLayer.contentsScale = scale

        centerOutlineLayer.bounds = CGRect(x: 0, y: 0, width: Self.pixelSize, height: Self.pixelSize)
        centerOutlineLayer.anchorPoint = .zero
        centerOutlineLayer.borderWidth = Self.centerOutlineWidth
        centerOutlineLayer.borderColor = Theme.accent.cgColor
        centerOutlineLayer.contentsScale = scale

        addSublayer(pixelsLayer)
        addSublayer(centerOutlineLayer)
    }

    /// Core Animation's copy for presentation layers. Never shown, so it gets
    /// fresh, empty sublayer references.
    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Shows the pixels around `cursorLocal`, a point in the display's local
    /// coordinates (bottom-left origin). Call inside a transaction with
    /// actions disabled.
    func update(cursorLocal: CGPoint, frozen: FrozenDisplay) {
        let image = frozen.captured.image
        let scale = frozen.captured.scale
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return }

        // The pixel containing the hot spot, in image pixels (top-left origin).
        // `cursorLocal.y == displayHeight` is the top row, 0.
        let centerX = Self.clamp(Int((cursorLocal.x * scale).rounded(.down)), 0, width - 1)
        let centerY = Self.clamp(Int(((frozen.frame.height - cursorLocal.y) * scale).rounded(.down)), 0, height - 1)

        // The 11 × 11 square around it, shifted to stay inside the image.
        let radius = Self.sampleSide / 2
        let originX = Self.clamp(centerX - radius, 0, max(0, width - Self.sampleSide))
        let originY = Self.clamp(centerY - radius, 0, max(0, height - Self.sampleSide))
        let sample = CGRect(x: originX, y: originY, width: Self.sampleSide, height: Self.sampleSide)

        if sample != shownSample {
            pixelsLayer.contents = image.cropping(to: sample)
            shownSample = sample
        }

        // The outline follows the center pixel, which moves off the sample's
        // center when the sample is shifted at an image edge. Layer y grows
        // upward, image rows grow downward.
        let column = centerX - originX
        let row = centerY - originY
        centerOutlineLayer.position = CGPoint(
            x: CGFloat(column) * Self.pixelSize,
            y: CGFloat(Self.sampleSide - 1 - row) * Self.pixelSize
        )
    }

    private static func clamp(_ value: Int, _ lower: Int, _ upper: Int) -> Int {
        min(max(value, lower), upper)
    }
}
