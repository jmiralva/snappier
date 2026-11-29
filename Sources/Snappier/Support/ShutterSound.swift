import AppKit
import SnappierCore

/// The system's screen-capture sound, played when a screenshot is taken.
@MainActor
enum ShutterSound {
    private static let soundURL = URL(
        fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif"
    )

    /// Loaded once; `nil` if the file is missing, which keeps Snappier silent.
    private static let sound = NSSound(contentsOf: soundURL, byReference: true)

    /// System Settings › Sound › "Play user interface sound effects", stored
    /// in the global domain; missing means on.
    private static var systemUISoundsEnabled: Bool {
        (UserDefaults.standard.object(forKey: "com.apple.sound.uiaudio.enabled") as? Int ?? 1) != 0
    }

    static func play() {
        guard Preferences().playsShutterSound, systemUISoundsEnabled, let sound else { return }
        // Restart rather than skip when captures come in quick succession.
        sound.stop()
        sound.play()
    }
}
