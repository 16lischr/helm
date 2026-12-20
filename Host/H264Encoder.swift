import CoreMedia
import CoreVideo
import Foundation
import HelmKit
import VideoToolbox

private func helmEncoderOutputCallback(
    _ outputCallbackRefCon: UnsafeMutableRawPointer?,
    _ sourceFrameRefCon: UnsafeMutableRawPointer?,
    _ status: OSStatus,
    _ infoFlags: VTEncodeInfoFlags,
    _ sampleBuffer: CMSampleBuffer?
) {
    guard status == noErr, let outputCallbackRefCon, let sampleBuffer else { return }
    let encoder = Unmanaged<H264Encoder>.fromOpaque(outputCallbackRefCon).takeUnretainedValue()
    encoder.handleEncodedFrame(sampleBuffer)
}

/// Low-latency H.264 encoder. Outputs AVCC-style frames, prefixing SPS/PPS on
/// every keyframe so a client can start decoding at any IDR.
final class H264Encoder: @unchecked Sendable {
    let width: Int
    let height: Int
    let frameRate: Int
    let bitrate: Int

    private let onFrame: @Sendable (VideoFrame) -> Void
    private let onError: @Sendable (String) -> Void
    private let queue = DispatchQueue(label: "studio.helm.encoder")
    private var session: VTCompressionSession?
    private var forceKeyframe = true
    private var invalidated = false

    init(
        width: Int,
        height: Int,
        frameRate: Int,
        bitrate: Int,
        onFrame: @escaping @Sendable (VideoFrame) -> Void,
        onError: @escaping @Sendable (String) -> Void
    ) {
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.bitrate = bitrate
        self.onFrame = onFrame
        self.onError = onError
    }

    func start() throws {
        var newSession: VTCompressionSession?
        let sourceAttributes: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey: width,
            kCVPixelBufferHeightKey: height,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ]
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: Int32(width),
            height: Int32(height),
            codecType: kCMVideoCodecType_H264,
            encoderSpecification: nil,
            imageBufferAttributes: sourceAttributes as CFDictionary,
            compressedDataAllocator: nil,
            outputCallback: helmEncoderOutputCallback,
            refcon: refcon,
            compressionSessionOut: &newSession
        )
        guard status == noErr, let newSession else {
            throw NSError(domain: "studio.helm.encoder", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "Could not create the H.264 encoder (\(status))."])
        }
        self.session = newSession

        setProperty(newSession, kVTCompressionPropertyKey_RealTime, kCFBooleanTrue)
        setProperty(newSession, kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_H264_High_AutoLevel)
        setProperty(newSession, kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse)
        setProperty(newSession, kVTCompressionPropertyKey_MaxKeyFrameInterval, (frameRate * 2) as CFNumber)
        setProperty(newSession, kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, 2 as CFNumber)
        setProperty(newSession, kVTCompressionPropertyKey_ExpectedFrameRate, frameRate as CFNumber)
        setProperty(newSession, kVTCompressionPropertyKey_AverageBitRate, bitrate as CFNumber)
        setProperty(newSession, kVTCompressionPropertyKey_DataRateLimits, [bitrate / 8, 1] as CFArray)
        VTCompressionSessionPrepareToEncodeFrames(newSession)
    }

    private func setProperty(_ session: VTCompressionSession, _ key: CFString, _ value: CFTypeRef) {
        VTSessionSetProperty(session, key: key, value: value)
    }

    func encode(_ pixelBuffer: CVPixelBuffer, presentationTime: CMTime) {
        queue.async { [weak self] in
            guard let self, let session = self.session, !self.invalidated else { return }
            var properties: CFDictionary?
            if self.forceKeyframe {
                self.forceKeyframe = false
                properties = [kVTEncodeFrameOptionKey_ForceKeyFrame as String: true] as CFDictionary
            }
            let status = VTCompressionSessionEncodeFrame(
                session,
                imageBuffer: pixelBuffer,
                presentationTimeStamp: presentationTime,
                duration: .invalid,
                frameProperties: properties,
                sourceFrameRefcon: nil,
                infoFlagsOut: nil
            )
            if status != noErr {
                self.onError("H.264 encode failed (\(status)).")
            }
        }
    }

    func requestKeyframe() {
        queue.async { [weak self] in
            self?.forceKeyframe = true
        }
    }

    func invalidate() {
        queue.sync {
            guard !invalidated, let session else { return }
            invalidated = true
            VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
            VTCompressionSessionInvalidate(session)
            self.session = nil
        }
    }

    deinit {
        if !invalidated {
            if let session {
                VTCompressionSessionInvalidate(session)
            }
        }
    }

    // MARK: - Output

    fileprivate func handleEncodedFrame(_ sampleBuffer: CMSampleBuffer) {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
              let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else {
            return
        }

        var totalLength = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(
            dataBuffer,
            atOffset: 0,
            lengthAtOffsetOut: nil,
            totalLengthOut: &totalLength,
            dataPointerOut: &dataPointer
        ) == kCMBlockBufferNoErr, let dataPointer, totalLength > 0 else {
            return
        }
        let body = Data(bytes: dataPointer, count: totalLength)
        let isKeyframe = Self.containsKeyframeNAL(body)

        var output = Data(capacity: body.count + 128)
        if isKeyframe {
            var parameterCount = 0
            CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                formatDescription,
                parameterSetIndex: 0,
                parameterSetPointerOut: nil,
                parameterSetSizeOut: nil,
                parameterSetCountOut: &parameterCount,
                nalUnitHeaderLengthOut: nil
            )
            for index in 0..<parameterCount {
                var parameterPointer: UnsafePointer<UInt8>?
                var parameterSize = 0
                let status = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                    formatDescription,
                    parameterSetIndex: index,
                    parameterSetPointerOut: &parameterPointer,
                    parameterSetSizeOut: &parameterSize,
                    parameterSetCountOut: nil,
                    nalUnitHeaderLengthOut: nil
                )
                if status == noErr, let parameterPointer, parameterSize > 0 {
                    let parameterSet = Data(bytes: parameterPointer, count: parameterSize)
                    output.appendUInt32(UInt32(parameterSet.count))
                    output.append(parameterSet)
                }
            }
        }
        output.append(body)

        let dimensions = CMVideoFormatDescriptionGetDimensions(formatDescription)
        let frame = VideoFrame(
            isKeyframe: isKeyframe,
            width: Int(dimensions.width),
            height: Int(dimensions.height),
            data: output
        )
        onFrame(frame)
    }

    private static func containsKeyframeNAL(_ avcc: Data) -> Bool {
        var offset = 0
        while offset + 4 <= avcc.count {
            let length = Int(avcc.readUInt32(at: offset))
            offset += 4
            guard length > 0, offset + length <= avcc.count else { break }
            let nalType = avcc[avcc.startIndex + offset] & 0x1F
            if nalType == 5 || nalType == 7 { return true }
            offset += length
        }
        return false
    }
}
