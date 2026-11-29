import CoreGraphics
import SnappierCore

/// One display as it looked when the Overlay opened.
struct FrozenDisplay: Sendable {
    let displayID: CGDirectDisplayID
    /// The display's `NSScreen.frame`, in AppKit global points.
    let frame: CGRect
    let captured: CapturedImage
}

/// What the Overlay lets the user pick.
enum OverlayMode {
    /// Drag a Selection; `Space` takes the whole display.
    case area
    /// Click a window. The windows are front to back, frames in AppKit global points.
    case window([WindowInfo])
}

/// How the Overlay ended.
enum OverlayOutcome: Equatable {
    /// A Selection in display-local points, bottom-left origin.
    case selection(displayID: CGDirectDisplayID, localRect: CGRect)
    case wholeDisplay(CGDirectDisplayID)
    case window(WindowInfo)
    case cancelled
}
