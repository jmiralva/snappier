import AppKit
import QuartzCore

/// The Overlay's mode pill: "Screenshot", or "Recording · Mic off", with the
/// keys that switch it.
final class OverlayPillLayer: CALayer {
    struct Content: Equatable {
        var isRecording: Bool
        var micOn: Bool
        /// "S", "V", "M" from the keymap; nil when a key isn't set.
        var screenshotKey: String?
        var recordingKey: String?
        var micKey: String?
    }

    private let textLayer = CATextLayer()
    private let dotLayer = CALayer()
    private static let height: CGFloat = 26
    private static let padding: CGFloat = 12

    var content: Content? {
        didSet { update() }
    }

    override init() {
        super.init()
        backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        cornerRadius = Self.height / 2
        borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        borderWidth = 0.5
        dotLayer.cornerRadius = 4
        dotLayer.backgroundColor = NSColor.systemRed.cgColor
        textLayer.alignmentMode = .left
        textLayer.truncationMode = .none
        addSublayer(dotLayer)
        addSublayer(textLayer)
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var contentsScale: CGFloat {
        didSet { textLayer.contentsScale = contentsScale }
    }

    private var attributed = NSAttributedString()

    private func update() {
        guard let content else { return }
        let strong: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let soft: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .regular),
            .foregroundColor: NSColor.white.withAlphaComponent(0.6),
        ]
        let text = NSMutableAttributedString()
        if content.isRecording {
            text.append(NSAttributedString(string: "Recording", attributes: strong))
            text.append(NSAttributedString(string: content.micOn ? "  ·  Mic on" : "  ·  Mic off", attributes: strong))
            if let key = content.micKey { text.append(NSAttributedString(string: " (\(key))", attributes: soft)) }
            if let key = content.screenshotKey { text.append(NSAttributedString(string: "   \(key) Screenshot", attributes: soft)) }
        } else {
            text.append(NSAttributedString(string: "Screenshot", attributes: strong))
            if let key = content.recordingKey { text.append(NSAttributedString(string: "   \(key) Record", attributes: soft)) }
        }
        attributed = text
        textLayer.string = text
        dotLayer.isHidden = !content.isRecording
        layoutSublayers()
    }

    override func preferredFrameSize() -> CGSize {
        let textWidth = ceil(attributed.size().width)
        let dot: CGFloat = content?.isRecording == true ? 14 : 0
        return CGSize(width: textWidth + dot + 2 * Self.padding, height: Self.height)
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let textSize = attributed.size()
        var x = Self.padding
        if content?.isRecording == true {
            dotLayer.frame = CGRect(x: x, y: (bounds.height - 8) / 2, width: 8, height: 8)
            x += 14
        }
        textLayer.frame = CGRect(x: x, y: (bounds.height - ceil(textSize.height)) / 2, width: ceil(textSize.width) + 2, height: ceil(textSize.height))
        CATransaction.commit()
    }
}
