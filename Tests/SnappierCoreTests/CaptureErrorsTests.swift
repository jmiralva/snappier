import Foundation
import ScreenCaptureKit
import Testing
@testable import SnappierCore

@Test func userDeclinedIsPermissionError() {
    #expect(CaptureErrors.isPermissionError(NSError(domain: SCStreamErrorDomain, code: SCStreamError.Code.userDeclined.rawValue)))
}

@Test func otherStreamErrorIsNotPermissionError() {
    #expect(!CaptureErrors.isPermissionError(NSError(domain: SCStreamErrorDomain, code: SCStreamError.Code.failedToStart.rawValue)))
}

@Test func otherDomainIsNotPermissionError() {
    #expect(!CaptureErrors.isPermissionError(CocoaError(.fileWriteFileExists)))
}
