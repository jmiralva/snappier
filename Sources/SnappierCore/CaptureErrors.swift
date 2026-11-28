import Foundation
import ScreenCaptureKit

public enum CaptureErrors {
    /// True when ScreenCaptureKit failed because the user has not granted
    /// (or has declined) Screen Recording permission.
    public static func isPermissionError(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == SCStreamErrorDomain
            && nsError.code == SCStreamError.Code.userDeclined.rawValue
    }
}
