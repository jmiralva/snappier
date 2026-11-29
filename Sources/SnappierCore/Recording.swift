import CoreGraphics
import Foundation

/// Overlay actions that have a key. `Esc` (cancel) is fixed and not listed.
public enum OverlayAction: String, CaseIterable, Codable, Sendable {
    case screenshotMode, recordingMode, toggleMic, wholeDisplay
}

extension Keymap where Action == OverlayAction {
    /// The defaults from the spec.
    public static let overlayDefaults = Keymap([
        .screenshotMode: KeyCombo("s"),
        .recordingMode: KeyCombo("v"),
        .toggleMic: KeyCombo("m"),
        .wholeDisplay: KeyCombo(KeyCombo.Named.space),
    ])
}

/// Fixed numbers and geometry for Recordings.
public enum RecordingRules {
    public static let framesPerSecond = 30
    public static let countdownSeconds = 3
    /// Recordings stop on their own after 5 minutes.
    public static let maximumDuration: Duration = .seconds(300)

    /// ScreenCaptureKit's `sourceRect`: display points with a top-left origin,
    /// from a Selection in display-local points with a bottom-left origin.
    /// Snapped to whole pixels so the output size matches it exactly.
    public static func sourceRect(forLocal local: CGRect, displayHeight: CGFloat, scale: CGFloat) -> CGRect {
        let flipped = CGRect(x: local.minX, y: displayHeight - local.maxY, width: local.width, height: local.height)
        let s = max(scale, 1)
        let minX = (flipped.minX * s).rounded() / s
        let minY = (flipped.minY * s).rounded() / s
        let size = outputSize(for: flipped.size, scale: s)
        return CGRect(x: minX, y: minY, width: CGFloat(size.width) / s, height: CGFloat(size.height) / s)
    }

    /// The video's size in pixels: Retina resolution, rounded to even numbers
    /// as H.264 requires, and at least 2×2.
    public static func outputSize(for points: CGSize, scale: CGFloat) -> (width: Int, height: Int) {
        func even(_ v: CGFloat) -> Int { max(2, Int((v * max(scale, 1) / 2).rounded()) * 2) }
        return (even(points.width), even(points.height))
    }

    /// "0:07", "4:59", "1:02:03".
    public static func durationText(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
