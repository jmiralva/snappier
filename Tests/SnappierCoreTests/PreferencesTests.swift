import Foundation
import Testing
@testable import SnappierCore

@Suite struct PreferencesTests {
    private func makePreferences() -> Preferences {
        let name = "PreferencesTests-\(UUID().uuidString)"
        return Preferences(defaults: UserDefaults(suiteName: name)!)
    }

    @Test func defaultsApplyWhenUnset() {
        let preferences = makePreferences()
        #expect(preferences.libraryFolder.path == Library.defaultFolder.standardizedFileURL.path)
        #expect(preferences.isUsingDefaultLibraryFolder)
        #expect(preferences.playsShutterSound)
        #expect(preferences.microphoneID == nil)
    }

    @Test func libraryFolderRoundTrips() {
        let preferences = makePreferences()
        preferences.libraryFolder = URL(fileURLWithPath: "/tmp/Somewhere/../Captures")
        #expect(preferences.libraryFolder.path == "/tmp/Captures")
        #expect(!preferences.isUsingDefaultLibraryFolder)
    }

    @Test func choosingTheDefaultFolderClearsTheSetting() {
        let preferences = makePreferences()
        preferences.libraryFolder = URL(fileURLWithPath: "/tmp/Captures")
        preferences.libraryFolder = Library.defaultFolder
        #expect(preferences.defaults.string(forKey: Preferences.Key.libraryFolder) == nil)
        #expect(preferences.isUsingDefaultLibraryFolder)
    }

    @Test func relativeFolderPathFallsBackToDefault() {
        let preferences = makePreferences()
        preferences.defaults.set("Pictures/Elsewhere", forKey: Preferences.Key.libraryFolder)
        #expect(preferences.isUsingDefaultLibraryFolder)
    }

    @Test func shutterSoundCanBeTurnedOff() {
        let preferences = makePreferences()
        preferences.playsShutterSound = false
        #expect(!preferences.playsShutterSound)
    }

    @Test func emptyMicrophoneMeansSystemDefault() {
        let preferences = makePreferences()
        preferences.microphoneID = "BuiltInMicrophoneDevice"
        #expect(preferences.microphoneID == "BuiltInMicrophoneDevice")
        preferences.microphoneID = ""
        #expect(preferences.microphoneID == nil)
        #expect(preferences.defaults.object(forKey: Preferences.Key.microphoneID) == nil)
    }
}
