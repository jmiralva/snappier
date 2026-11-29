import CoreGraphics
import Foundation
import ScreenCaptureKit
import SnappierCore

/// Captures still images of a display with ScreenCaptureKit, at full pixel
/// resolution, without the cursor and without Snappier's own windows.
struct ScreenCapturer: Sendable {
    enum CaptureError: LocalizedError {
        case displayNotFound(CGDirectDisplayID)

        var errorDescription: String? {
            switch self {
            case .displayNotFound(let id):
                "No shareable display matches display ID \(id)."
            }
        }
    }

    private static let snappierBundleID = AppIdentity.bundleID

    func captureDisplay(_ id: CGDirectDisplayID) async throws -> CapturedImage {
        let content = try await SCShareableContent.current
        guard let display = content.displays.first(where: { $0.displayID == id }) else {
            throw CaptureError.displayNotFound(id)
        }

        let filter = SCContentFilter(
            display: display,
            excludingApplications: content.applications.filter {
                $0.bundleIdentifier == Self.snappierBundleID
            },
            exceptingWindows: []
        )
        let scale = CGFloat(SCShareableContent.info(for: filter).pointPixelScale)

        let configuration = SCStreamConfiguration()
        configuration.width = Int((CGFloat(display.width) * scale).rounded())
        configuration.height = Int((CGFloat(display.height) * scale).rounded())
        configuration.showsCursor = false

        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )
        return CapturedImage(image: image, scale: scale, capturedAt: Date())
    }

    /// True when `error` means the user has not granted Screen Recording access.
    static func isPermissionError(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == SCStreamErrorDomain
            && nsError.code == SCStreamError.Code.userDeclined.rawValue
    }
}
