import CoreGraphics
import CoreMedia
import Foundation
import HelmKit
import ScreenCaptureKit

struct CaptureDescriptor: Sendable {
    let displayID: CGDirectDisplayID
    let pixelWidth: Int
    let pixelHeight: Int
    let pointWidth: Double
    let pointHeight: Double
}

enum ScreenCaptureError: LocalizedError {
    case noDisplay
    case permissionDenied

    var errorDescription: String? {
        switch self {
        case .noDisplay: "No shareable display was found."
        case .permissionDenied: "Screen Recording permission is needed. Allow Helm Host in System Settings, then relaunch it."
        }
    }
}

/// Captures the main display with ScreenCaptureKit and hands raw pixel buffers
/// to the H.264 encoder. ScreenCaptureKit requires Screen Recording permission.
final class ScreenCaptureEngine: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let onFrame: @Sendable (CVPixelBuffer, CMTime) -> Void
    private let onError: @Sendable (String) -> Void
    private let outputQueue = DispatchQueue(label: "studio.helm.capture", qos: .userInteractive)
    private var stream: SCStream?
    private let stateLock = NSLock()
    private var stopped = false

    init(
        onFrame: @escaping @Sendable (CVPixelBuffer, CMTime) -> Void,
        onError: @escaping @Sendable (String) -> Void
    ) {
        self.onFrame = onFrame
        self.onError = onError
    }

    func start(quality: VideoQuality) async throws -> CaptureDescriptor {
        guard CGPreflightScreenCaptureAccess() else {
            throw ScreenCaptureError.permissionDenied
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let mainID = CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == mainID }) ?? content.displays.first else {
            throw ScreenCaptureError.noDisplay
        }

        let displayID = display.displayID
        let bounds = CGDisplayBounds(displayID)
        let nativeWidth = max(2, CGDisplayPixelsWide(displayID))
        let nativeHeight = max(2, CGDisplayPixelsHigh(displayID))
        let scale = min(1.0, Double(quality.maxDimension) / Double(nativeWidth))
        let width = max(2, Int(Double(nativeWidth) * scale) & ~1)
        let height = max(2, Int(Double(nativeHeight) * scale) & ~1)

        let configuration = SCStreamConfiguration()
        configuration.width = width
        configuration.height = height
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(quality.frameRate))
        configuration.queueDepth = 4
        configuration.showsCursor = true
        configuration.capturesAudio = false
        configuration.pixelFormat = kCVPixelFormatType_32BGRA

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: outputQueue)
        try await stream.startCapture()
        stateLock.withLock {
            self.stream = stream
            self.stopped = false
        }

        return CaptureDescriptor(
            displayID: displayID,
            pixelWidth: width,
            pixelHeight: height,
            pointWidth: Double(bounds.width),
            pointHeight: Double(bounds.height)
        )
    }

    func stop() async {
        let current: SCStream? = stateLock.withLock {
            stopped = true
            let value = stream
            stream = nil
            return value
        }
        if let current {
            try? await current.stopCapture()
        }
    }

    // MARK: - SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard outputType == .screen,
              sampleBuffer.isValid,
              CMSampleBufferDataIsReady(sampleBuffer),
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }
        let isStopped = stateLock.withLock { stopped }
        guard !isStopped else { return }
        onFrame(pixelBuffer, CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
    }

    // MARK: - SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let isStopped = stateLock.withLock { stopped }
        guard !isStopped else { return }
        onError(error.localizedDescription)
    }
}
