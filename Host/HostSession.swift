import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import HelmKit

struct ActiveSessionSummary: Identifiable, Equatable, Sendable {
    let id: UUID
    let clientName: String
    let clientId: String
    let mode: AuthMode
    let connectedAt: Date
    var displayName: String
    var pixelWidth: Int
    var pixelHeight: Int
    var quality: VideoQuality
    var stats: SessionStats?
    var lastActivity: String?
}

enum HostSessionEvent: Sendable {
    case info(SessionInfo)
    case stats(SessionStats)
    case quality(VideoQuality)
    case activity(String)
    case ended(String)
}

/// A bounded outbound video queue. If the network falls behind, stale
/// non-keyframes are dropped instead of building an ever-growing backlog.
private actor VideoSender {
    private let channel: SecureChannel
    private var queue: [VideoFrame] = []
    private var draining = false

    init(channel: SecureChannel) {
        self.channel = channel
    }

    func enqueue(_ frame: VideoFrame) async {
        queue.append(frame)
        while queue.count > 4 {
            if let index = queue.firstIndex(where: { !$0.isKeyframe }) {
                queue.remove(at: index)
            } else {
                queue.removeFirst()
            }
        }
        guard !draining else { return }
        draining = true
        while !queue.isEmpty {
            let next = queue.removeFirst()
            do {
                try await channel.send(.video(next))
            } catch {
                queue.removeAll()
                break
            }
        }
        draining = false
    }
}

/// One connected client: captures (or synthesizes) frames, encodes H.264,
/// streams them, and injects incoming input events on the Mac.
final class HostSession: @unchecked Sendable {
    let id = UUID()
    let clientName: String
    let clientId: String
    let mode: AuthMode
    let connectedAt = Date()
    let hostName: String

    private let demoMode: Bool
    private let channel: SecureChannel
    private let sender: VideoSender
    private let onEvent: @Sendable (UUID, HostSessionEvent) -> Void
    private let stateLock = NSLock()
    private var quality: VideoQuality
    private var stopped = false
    private var capture: ScreenCaptureEngine?
    private var encoder: H264Encoder?
    private var demoSource: DemoFrameSource?
    private var injector: InputInjector?
    private var receiveTask: Task<Void, Never>?
    private var statsTask: Task<Void, Never>?
    private var pipelineGeneration = 0
    private var bytesWindow = 0
    private var framesWindow = 0

    init(
        channel: SecureChannel,
        clientId: String,
        clientName: String,
        mode: AuthMode,
        hostName: String,
        quality: VideoQuality,
        demoMode: Bool,
        onEvent: @escaping @Sendable (UUID, HostSessionEvent) -> Void
    ) {
        self.channel = channel
        self.clientId = clientId
        self.clientName = clientName
        self.mode = mode
        self.hostName = hostName
        self.quality = quality
        self.demoMode = demoMode
        self.sender = VideoSender(channel: channel)
        self.onEvent = onEvent
    }

    var initialSummary: ActiveSessionSummary {
        ActiveSessionSummary(
            id: id,
            clientName: clientName,
            clientId: clientId,
            mode: mode,
            connectedAt: connectedAt,
            displayName: demoMode ? "Helm Demo Desktop" : "Built-in Display",
            pixelWidth: 0,
            pixelHeight: 0,
            quality: quality,
            stats: nil,
            lastActivity: nil
        )
    }

    func start() async {
        guard !isStopped else { return }
        receiveTask = Task { [weak self] in await self?.receiveLoop() }
        statsTask = Task { [weak self] in await self?.statsLoop() }
        do {
            try await startPipeline(quality: currentQuality)
        } catch {
            await fail(reason: Self.friendlyMessage(for: error), notifyPeer: true)
        }
    }

    /// Ends the session on behalf of the host UI.
    func stopFromHost() async {
        await stop(reason: "The Mac ended the session.", notifyPeer: true)
    }

    // MARK: - Pipeline

    private var isStopped: Bool {
        stateLock.withLock { stopped }
    }

    private var currentQuality: VideoQuality {
        stateLock.withLock { quality }
    }

    private func startPipeline(quality: VideoQuality) async throws {
        await teardownPipeline()
        let generation: Int = stateLock.withLock {
            pipelineGeneration += 1
            return pipelineGeneration
        }

        if demoMode {
            let encoder = H264Encoder(
                width: 1440,
                height: 900,
                frameRate: 15,
                bitrate: min(quality.bitrate, 5_000_000),
                onFrame: { [weak self] frame in self?.frameReady(frame, generation: generation) },
                onError: { [weak self] message in Task { await self?.fail(reason: message, notifyPeer: true) } }
            )
            try encoder.start()
            let demo = DemoFrameSource { [weak self] pixelBuffer, pts in
                self?.encode(pixelBuffer, pts, generation: generation)
            }
            stateLock.withLock {
                self.encoder = encoder
                self.demoSource = demo
                self.capture = nil
                self.injector = nil
            }
            demo.start()
            let info = SessionInfo(
                hostName: hostName,
                displayName: "Helm Demo Desktop",
                pixelWidth: 1440,
                pixelHeight: 900,
                pointWidth: 1440,
                pointHeight: 900
            )
            try await channel.send(.control(.sessionInfo(info)))
            onEvent(id, .info(info))
            return
        }

        let capture = ScreenCaptureEngine(
            onFrame: { [weak self] pixelBuffer, pts in
                self?.encode(pixelBuffer, pts, generation: generation)
            },
            onError: { [weak self] message in Task { await self?.fail(reason: message, notifyPeer: true) } }
        )
        let descriptor = try await capture.start(quality: quality)
        guard !isStopped, generation == stateLock.withLock({ pipelineGeneration }) else {
            await capture.stop()
            return
        }
        let encoder = H264Encoder(
            width: descriptor.pixelWidth,
            height: descriptor.pixelHeight,
            frameRate: quality.frameRate,
            bitrate: quality.bitrate,
            onFrame: { [weak self] frame in self?.frameReady(frame, generation: generation) },
            onError: { [weak self] message in Task { await self?.fail(reason: message, notifyPeer: true) } }
        )
        try encoder.start()
        let injector = InputInjector(displayID: descriptor.displayID)
        stateLock.withLock {
            self.capture = capture
            self.encoder = encoder
            self.demoSource = nil
            self.injector = injector
        }
        let info = SessionInfo(
            hostName: hostName,
            displayName: "Built-in Display",
            pixelWidth: descriptor.pixelWidth,
            pixelHeight: descriptor.pixelHeight,
            pointWidth: descriptor.pointWidth,
            pointHeight: descriptor.pointHeight
        )
        try await channel.send(.control(.sessionInfo(info)))
        if !CGPreflightPostEventAccess() {
            try? await channel.send(.control(.notice("Accessibility isn't enabled on the Mac yet. You can see the screen, but clicks and keys won't land until it's switched on in System Settings.")))
        }
        onEvent(id, .info(info))
    }

    private func teardownPipeline() async {
        let resources: (ScreenCaptureEngine?, H264Encoder?, DemoFrameSource?) = stateLock.withLock {
            let values = (capture, encoder, demoSource)
            capture = nil
            encoder = nil
            demoSource = nil
            injector = nil
            return values
        }
        resources.2?.stop()
        if let capture = resources.0 {
            await capture.stop()
        }
        resources.1?.invalidate()
    }

    private func encode(_ pixelBuffer: CVPixelBuffer, _ pts: CMTime, generation: Int) {
        let current = stateLock.withLock { () -> H264Encoder? in
            guard pipelineGeneration == generation, !stopped else { return nil }
            return encoder
        }
        current?.encode(pixelBuffer, presentationTime: pts)
    }

    private func frameReady(_ frame: VideoFrame, generation: Int) {
        let accepted = stateLock.withLock { () -> Bool in
            guard pipelineGeneration == generation, !stopped else { return false }
            bytesWindow += frame.data.count + 32
            framesWindow += 1
            return true
        }
        guard accepted else { return }
        Task { [sender] in
            await sender.enqueue(frame)
        }
    }

    // MARK: - Receive loops

    private func receiveLoop() async {
        do {
            while !Task.isCancelled {
                let message = try await channel.receiveMessage()
                switch message {
                case .input(let event):
                    await handleInput(event)
                case .control(let control):
                    await handleControl(control)
                case .ping:
                    try await channel.send(.pong)
                case .video, .pong:
                    break
                }
            }
        } catch {
            if !isStopped {
                await fail(reason: Self.friendlyCloseReason(error), notifyPeer: false)
            }
        }
    }

    private func handleControl(_ control: ControlMessage) async {
        switch control {
        case .setQuality(let requested):
            guard requested != currentQuality, !isStopped else { return }
            stateLock.withLock { quality = requested }
            onEvent(id, .quality(requested))
            do {
                try await startPipeline(quality: requested)
            } catch {
                await fail(reason: Self.friendlyMessage(for: error), notifyPeer: true)
            }
        case .ping(let identifier):
            try? await channel.send(.control(.pong(identifier)))
        case .disconnect:
            await stop(reason: "Client disconnected.", notifyPeer: false)
        case .sessionInfo, .pong, .stats, .notice, .error:
            break
        }
    }

    private func handleInput(_ event: InputEvent) async {
        if demoMode {
            if let label = Self.activityLabel(for: event) {
                onEvent(id, .activity(label))
            }
            return
        }
        let injector = stateLock.withLock { self.injector }
        injector?.handle(event)
        if let label = Self.activityLabel(for: event) {
            onEvent(id, .activity(label))
        }
    }

    private func statsLoop() async {
        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
            guard !isStopped else { return }
            let (bytes, frames) = stateLock.withLock { () -> (Int, Int) in
                let snapshot = (bytesWindow, framesWindow)
                bytesWindow = 0
                framesWindow = 0
                return snapshot
            }
            let stats = SessionStats(
                fps: Double(frames),
                megabitsPerSecond: Double(bytes) * 8 / 1_000_000
            )
            onEvent(id, .stats(stats))
            try? await channel.send(.control(.stats(stats)))
        }
    }

    // MARK: - Shutdown

    private func fail(reason: String, notifyPeer: Bool) async {
        await stop(reason: reason, notifyPeer: notifyPeer)
    }

    private func stop(reason: String, notifyPeer: Bool) async {
        let alreadyStopped: Bool = stateLock.withLock {
            if stopped { return true }
            stopped = true
            return false
        }
        guard !alreadyStopped else { return }
        if notifyPeer {
            try? await channel.send(.control(.disconnect(reason)))
        }
        receiveTask?.cancel()
        statsTask?.cancel()
        await teardownPipeline()
        await channel.close()
        onEvent(id, .ended(reason))
    }

    private static func friendlyMessage(for error: Error) -> String {
        if let captureError = error as? ScreenCaptureError {
            return captureError.localizedDescription
        }
        if let protocolError = error as? HelmProtocolError {
            return protocolError.localizedDescription
        }
        return error.localizedDescription
    }

    private static func friendlyCloseReason(_ error: Error) -> String {
        if let protocolError = error as? HelmProtocolError, protocolError == .closed {
            return "Client disconnected."
        }
        return "Client disconnected."
    }

    private static func activityLabel(for event: InputEvent) -> String? {
        switch event {
        case .click(let button, let count, _):
            if button == .right { return "Right click" }
            return count > 1 ? "\(count)× click" : "Click"
        case .mouseDown(let button, _):
            return button == .left ? "Grab started" : "Right grab started"
        case .mouseUp(let button, _):
            return button == .left ? "Grab released" : "Right grab released"
        case .scroll:
            return "Scroll"
        case .key(let code, _):
            return "Key \(code)"
        case .text(let text):
            return text.isEmpty ? nil : "Typed \(text.count) character\(text.count == 1 ? "" : "s")"
        case .pointerMove:
            return nil
        }
    }
}
