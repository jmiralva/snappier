import AVFoundation
import Foundation
import ScreenCaptureKit
import SnappierCore

/// One Recording: ScreenCaptureKit streams a display (or part of it) at up
/// to 30 fps with the cursor, and an `AVAssetWriter` encodes it to an H.264
/// MP4. Snappier's own windows (the border, the countdown) are left out.
///
/// ScreenCaptureKit only sends a frame when something on screen changes, so
/// the writer ends the movie at the moment Stop was pressed and repeats the
/// last frame there; a still ending isn't cut short.
@MainActor
final class RecordingSession: NSObject {
    enum Failure: LocalizedError {
        case displayNotFound
        case noFrames

        var errorDescription: String? {
            switch self {
            case .displayNotFound: "The display to record is no longer connected."
            case .noFrames: "No video was recorded."
            }
        }
    }

    let outputURL: URL
    private var stream: SCStream?
    private var writer: StreamWriter?
    private var didStop = false

    /// The stream stopped by itself (a display was unplugged, permission was
    /// revoked). What was recorded so far can still be saved with `stop()`.
    var onUnexpectedStop: (@MainActor (Error) -> Void)?

    init(outputURL: URL) {
        self.outputURL = outputURL
    }

    /// Starts recording. `sourceRect` is in display points with a top-left
    /// origin; nil records the whole display.
    /// `microphoneID` picks an input device; nil uses the system default.
    func start(displayID: CGDirectDisplayID, sourceRect: CGRect?, microphone: Bool, microphoneID: String? = nil) async throws {
        let content = try await SCShareableContent.current
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw Failure.displayNotFound
        }
        let ownPID = getpid()
        let own = content.applications.filter { $0.processID == ownPID }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let scale = CGFloat(SCShareableContent.info(for: filter).pointPixelScale)
        let rect = sourceRect ?? CGRect(x: 0, y: 0, width: display.width, height: display.height)
        let size = RecordingRules.outputSize(for: rect.size, scale: scale)

        let configuration = SCStreamConfiguration()
        configuration.sourceRect = rect
        configuration.width = size.width
        configuration.height = size.height
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(RecordingRules.framesPerSecond))
        configuration.showsCursor = true
        configuration.capturesAudio = false
        configuration.captureMicrophone = microphone
        if microphone, let microphoneID {
            configuration.microphoneCaptureDeviceID = microphoneID
        }
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.queueDepth = 6

        let writer = try StreamWriter(url: outputURL, width: size.width, height: size.height, microphone: microphone)
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(writer, type: .screen, sampleHandlerQueue: writer.queue)
        if microphone {
            try stream.addStreamOutput(writer, type: .microphone, sampleHandlerQueue: writer.queue)
        }
        self.stream = stream
        self.writer = writer
        Log.capture.info("Recording \(size.width, privacy: .public)x\(size.height, privacy: .public) px of display \(displayID, privacy: .public), mic \(microphone, privacy: .public)")
        try await stream.startCapture()
    }

    /// Stops and waits until the MP4 is finished on disk.
    func stop() async throws {
        guard !didStop, let writer else { return }
        didStop = true
        let end = CMClockGetTime(CMClockGetHostTimeClock())
        if let stream {
            try? await stream.stopCapture()
        }
        stream = nil
        try await writer.finish(at: end)
    }
}

extension RecordingSession: SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Task { @MainActor in
            Log.capture.error("Recording stream stopped: \(error.localizedDescription, privacy: .public)")
            guard !self.didStop else { return }
            self.onUnexpectedStop?(error)
        }
    }
}

/// Receives ScreenCaptureKit's sample buffers on its own queue and writes them.
/// Everything mutable is only touched on `queue`.
private final class StreamWriter: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "dev.snappier.recording", qos: .userInitiated)
    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let audioInput: AVAssetWriterInput?
    private var sessionStarted = false
    private var lastFrame: CMSampleBuffer?
    private var lastFrameTime = CMTime.invalid

    init(url: URL, width: Int, height: Int, microphone: Bool) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let pixels = Double(width * height)
        videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                // About 6 bits per pixel per second: sharp text without huge files.
                AVVideoAverageBitRateKey: max(1_000_000, Int(pixels * 6)),
                AVVideoExpectedSourceFrameRateKey: RecordingRules.framesPerSecond,
                AVVideoMaxKeyFrameIntervalKey: RecordingRules.framesPerSecond * 2,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        videoInput.expectsMediaDataInRealTime = true
        writer.add(videoInput)
        if microphone {
            let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 96_000,
            ])
            audio.expectsMediaDataInRealTime = true
            writer.add(audio)
            audioInput = audio
        } else {
            audioInput = nil
        }
        super.init()
        guard writer.startWriting() else {
            throw writer.error ?? RecordingSession.Failure.noFrames
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sampleBuffer.isValid, writer.status == .writing else { return }
        switch type {
        case .screen:
            // Only complete frames carry new pixels; idle ones repeat the last.
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let rawStatus = attachments.first?[.status] as? Int,
                  SCFrameStatus(rawValue: rawStatus) == .complete else { return }
            let time = sampleBuffer.presentationTimeStamp
            if !sessionStarted {
                writer.startSession(atSourceTime: time)
                sessionStarted = true
            }
            if videoInput.isReadyForMoreMediaData, videoInput.append(sampleBuffer) {
                lastFrame = sampleBuffer
                lastFrameTime = time
            }
        case .microphone:
            guard sessionStarted, let audioInput, audioInput.isReadyForMoreMediaData else { return }
            audioInput.append(sampleBuffer)
        default:
            break
        }
    }

    /// Repeats the last frame at `end` so the movie lasts until Stop, then
    /// closes the file.
    func finish(at end: CMTime) async throws {
        let ready: Bool = queue.sync {
            guard sessionStarted, writer.status == .writing else { return false }
            let frameDuration = CMTime(value: 1, timescale: CMTimeScale(RecordingRules.framesPerSecond))
            let finalTime = CMTimeSubtract(end, frameDuration)
            if let lastFrame, CMTimeCompare(finalTime, lastFrameTime) > 0, videoInput.isReadyForMoreMediaData {
                var timing = CMSampleTimingInfo(duration: frameDuration, presentationTimeStamp: finalTime, decodeTimeStamp: .invalid)
                var copy: CMSampleBuffer?
                if CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: lastFrame, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &copy) == noErr, let copy {
                    videoInput.append(copy)
                }
            }
            lastFrame = nil
            videoInput.markAsFinished()
            audioInput?.markAsFinished()
            writer.endSession(atSourceTime: CMTimeMaximum(end, lastFrameTime))
            return true
        }
        guard ready else {
            writer.cancelWriting()
            throw writer.error ?? RecordingSession.Failure.noFrames
        }
        await writer.finishWriting()
        if writer.status != .completed {
            throw writer.error ?? RecordingSession.Failure.noFrames
        }
    }
}
