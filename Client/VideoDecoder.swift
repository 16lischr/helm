import AVFoundation
import CoreMedia
import Foundation
import HelmKit
import QuartzCore
import UIKit


struct DecodedSample {
    let sampleBuffer: CMSampleBuffer
    let formatChanged: Bool
}

/// Converts AVCC H.264 frames from the host into sample buffers for
/// `AVSampleBufferDisplayLayer`. Not thread-safe; call from one serial context.
struct H264SampleDecoder {
    private var formatDescription: CMVideoFormatDescription?
    private var width = 0
    private var height = 0

    mutating func decode(_ frame: VideoFrame) -> DecodedSample? {
        var formatChanged = false
        if frame.isKeyframe {
            let sameDimensions = formatDescription != nil && width == frame.width && height == frame.height
            if !sameDimensions {
                guard let sets = Self.parameterSets(in: frame.data),
                      let description = Self.makeFormatDescription(sps: sets.sps, pps: sets.pps) else {
                    return nil
                }
                formatDescription = description
                width = frame.width
                height = frame.height
                formatChanged = true
            }
        }
        guard let formatDescription else { return nil }
        guard let sampleBuffer = Self.makeSampleBuffer(from: frame.data, formatDescription: formatDescription, isKeyframe: frame.isKeyframe) else {
            return nil
        }
        return DecodedSample(sampleBuffer: sampleBuffer, formatChanged: formatChanged)
    }

    private static func parameterSets(in avcc: Data) -> (sps: Data, pps: Data)? {
        var offset = 0
        var sps: Data?
        var pps: Data?
        while offset + 4 <= avcc.count {
            let length = Int(avcc.readUInt32(at: offset))
            offset += 4
            guard length > 0, offset + length <= avcc.count else { break }
            let nal = avcc.subdata(in: offset..<(offset + length))
            let type = nal[nal.startIndex] & 0x1F
            if type == 7 { sps = nal }
            if type == 8 { pps = nal }
            offset += length
        }
        guard let sps, let pps else { return nil }
        return (sps, pps)
    }

    private static func makeFormatDescription(sps: Data, pps: Data) -> CMVideoFormatDescription? {
        var created: CMVideoFormatDescription?
        let status: OSStatus = sps.withUnsafeBytes { spsBuffer in
            pps.withUnsafeBytes { ppsBuffer in
                guard let spsBase = spsBuffer.bindMemory(to: UInt8.self).baseAddress,
                      let ppsBase = ppsBuffer.bindMemory(to: UInt8.self).baseAddress else {
                    return OSStatus(-1)
                }
                let pointers: [UnsafePointer<UInt8>] = [spsBase, ppsBase]
                let sizes: [Int] = [sps.count, pps.count]
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: kCFAllocatorDefault,
                    parameterSetCount: 2,
                    parameterSetPointers: pointers,
                    parameterSetSizes: sizes,
                    nalUnitHeaderLength: 4,
                    formatDescriptionOut: &created
                )
            }
        }
        return status == noErr ? created : nil
    }

    private static func makeSampleBuffer(from avcc: Data, formatDescription: CMVideoFormatDescription, isKeyframe: Bool) -> CMSampleBuffer? {
        let length = avcc.count
        guard length > 0 else { return nil }
        var blockBuffer: CMBlockBuffer?
        let createStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: length,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: length,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard createStatus == kCMBlockBufferNoErr, let blockBuffer else { return nil }
        let copyStatus: OSStatus = avcc.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return OSStatus(-1) }
            return CMBlockBufferReplaceDataBytes(with: base, blockBuffer: blockBuffer, offsetIntoDestination: 0, dataLength: length)
        }
        guard copyStatus == kCMBlockBufferNoErr else { return nil }

        var sampleBuffer: CMSampleBuffer?
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 60),
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
            decodeTimeStamp: .invalid
        )
        var sampleSize = length
        let sampleStatus = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDescription,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuffer
        )
        guard sampleStatus == noErr, let sampleBuffer else { return nil }
        CMSetAttachment(sampleBuffer, key: kCMSampleAttachmentKey_DisplayImmediately, value: kCFBooleanTrue, attachmentMode: kCMAttachmentMode_ShouldPropagate)
        if !isKeyframe {
            CMSetAttachment(sampleBuffer, key: kCMSampleAttachmentKey_NotSync, value: kCFBooleanTrue, attachmentMode: kCMAttachmentMode_ShouldPropagate)
        }
        return sampleBuffer
    }
}

/// Thread-safe bridge between the network receive loop and the display layer.
/// Drops delta frames until the first keyframe and recovers automatically if
/// the layer's decoder fails.
final class VideoSink: @unchecked Sendable {
    private let lock = NSLock()
    private weak var layer: AVSampleBufferDisplayLayer?
    private var decoder = H264SampleDecoder()
    private var waitingForKeyframe = true

    func attach(_ layer: AVSampleBufferDisplayLayer) {
        let changed: Bool = lock.withLock {
            if self.layer === layer { return false }
            self.layer = layer
            decoder = H264SampleDecoder()
            waitingForKeyframe = true
            return true
        }
        guard changed else { return }
        DispatchQueue.main.async {
            layer.videoGravity = .resizeAspect
            layer.backgroundColor = UIColor.black.cgColor
            layer.sampleBufferRenderer.flush()
        }
    }

    func enqueue(_ frame: VideoFrame) {
        lock.lock()
        guard let layer else {
            lock.unlock()
            return
        }
        if waitingForKeyframe {
            guard frame.isKeyframe else {
                lock.unlock()
                return
            }
            waitingForKeyframe = false
        }
        guard let decoded = decoder.decode(frame) else {
            waitingForKeyframe = true
            lock.unlock()
            return
        }
        lock.unlock()

        DispatchQueue.main.async { [weak self] in
            let renderer = layer.sampleBufferRenderer
            if renderer.status == .failed {
                renderer.flush()
                self?.lock.withLock { self?.waitingForKeyframe = true }
                return
            }
            if decoded.formatChanged {
                renderer.flush()
            }
            renderer.enqueue(decoded.sampleBuffer)
        }
    }
}
