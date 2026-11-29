import AppKit
import CoreText
import QuartzCore

/// A dark pill showing the Selection's size, such as "1280 × 720". It looks
/// the same in light and dark appearance.
final class SizeReadoutLayer: CALayer {
    private static let fontSize: CGFloat = 12
    private static let horizontalPadding: CGFloat = 8
    private static let verticalPadding: CGFloat = 4

    private let textLayer = CATextLayer()
    private let font = NSFont.monospacedDigitSystemFont(ofSize: SizeReadoutLayer.fontSize, weight: .regular)
    private var shownText: String?

    init(scale: CGFloat) {
        super.init()
        anchorPoint = .zero
        contentsScale = scale
        backgroundColor = NSColor.black.withAlphaComponent(0.75).cgColor

        textLayer.anchorPoint = .zero
        textLayer.contentsScale = scale
        textLayer.isWrapped = false
        textLayer.truncationMode = .none
        textLayer.alignmentMode = .left
        addSublayer(textLayer)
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

    /// Shows `text` and resizes the pill to fit it. Call inside a transaction
    /// with actions disabled.
    func update(text: String) {
        guard text != shownText else { return }
        shownText = text

        let string = NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: NSColor.white,
        ])
        let line = CTLineCreateWithAttributedString(string)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let lineWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        let textSize = CGSize(width: lineWidth.rounded(.up), height: (ascent + descent + leading).rounded(.up))

        textLayer.string = string
        textLayer.bounds = CGRect(origin: .zero, size: textSize)
        textLayer.position = CGPoint(x: Self.horizontalPadding, y: Self.verticalPadding)

        let size = CGSize(
            width: textSize.width + 2 * Self.horizontalPadding,
            height: textSize.height + 2 * Self.verticalPadding
        )
        bounds = CGRect(origin: .zero, size: size)
        cornerRadius = size.height / 2
    }
}
