import AppKit
import CoreGraphics

/// Finds the display the user is pointing at.
@MainActor
enum DisplayLocator {
    /// The display under the mouse cursor, or `nil` if none matches.
    static func displayUnderCursor() -> CGDirectDisplayID? {
        let mouseLocation = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: {
            NSMouseInRect(mouseLocation, $0.frame, false)
        }) else { return nil }
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return number.map { CGDirectDisplayID($0.uint32Value) }
    }
}
