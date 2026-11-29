import AppKit
import CoreGraphics
import SnappierCore

/// Finds the display the user is pointing at.
@MainActor
enum DisplayLocator {
    /// The display under the mouse cursor, or the nearest one when the cursor
    /// sits on an edge no screen frame contains. `nil` only when there are no screens.
    static func displayUnderCursor() -> CGDirectDisplayID? {
        let screens = NSScreen.screens
        guard let index = ScreenGeometry.screenIndex(
            containing: NSEvent.mouseLocation,
            frames: screens.map(\.frame)
        ) else { return nil }
        let number = screens[index].deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return number.map { CGDirectDisplayID($0.uint32Value) }
    }
}
