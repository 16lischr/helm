import CryptoKit
import Darwin
import Foundation
import HelmKit
import Network

/// Ordered, non-blocking outbound queue for input events. Appends happen
/// synchronously under a lock so taps, drags and key presses never overtake
/// one another while the encrypted channel is busy.
final class InputPump: @unchecked Sendable {
    private let channel: SecureChannel
    private let lock = NSLock()
    private var queue: [InputEvent] = []
    private var draining = false

    init(channel: SecureChannel) {
        self.channel = channel
    }

    func send(_ event: InputEvent) {
        let shouldDrain: Bool = lock.withLock {
            queue.append(event)
            if draining { return false }
            draining = true
            return true
        }
        if shouldDrain {
            Task { await self.drain() }
        }
    }

    private func drain() async {
        while true {
            let next: InputEvent? = lock.withLock {
                if queue.isEmpty {
                    draining = false
                    return nil
                }
                return queue.removeFirst()
            }
            guard let next else { return }
            do {
                try await channel.send(.input(next))
            } catch {
                lock.withLock {
                    queue.removeAll()
                    draining = false
                }
                return
            }
        }
    }
}

@MainActor
final class SessionController: ObservableObject, Identifiable {
    enum Phase: Equatable {
        case connecting
        case connected
        case failed(String)
        case ended(String)
    }

    let id = UUID()
    let host: SavedHost
    let videoSink = VideoSink()

    @Published private(set) var phase: Phase = .connecting
    @Published private(set) var sessionInfo: SessionInfo?
    @Published private(set) var stats: SessionStats?
    @Published private(set) var notice: String?
    @Published var quality: VideoQuality {
        didSet {
            guard quality != oldValue else { return }
            requestQuality(quality)
        }
    }

    private let identity: Curve25519.Signing.PrivateKey
    private let deviceName: String
    private var channel: SecureChannel?
    private var inputPump: InputPump?
    private var runTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private(set) var connectedAt: Date?

    init(host: SavedHost, identity: Curve25519.Signing.PrivateKey, deviceName: String, quality: VideoQuality = .balanced) {
        self.host = host
        self.identity = identity
        self.deviceName = deviceName
        self.quality = quality
    }

    func start() {
        guard runTask == nil else { return }
        phase = .connecting
        runTask = Task { [weak self] in
            await self?.run()
        }
    }

    func retry() {
        runTask?.cancel()
        runTask = nil
        let oldChannel = channel
        channel = nil
        inputPump = nil
        Task { await oldChannel?.close() }
        start()
    }

    func disconnect() {
        finish(.ended("Disconnected."))
    }

    func send(_ event: InputEvent) {
        inputPump?.send(event)
    }

    // MARK: - Session loop

    private func run() async {
        do {
            guard let port = UInt16(exactly: host.port) else {
                throw HelmProtocolError.invalidFrame("invalid port")
            }
            let transport = try await NWFrameTransport.connect(host: host.address, port: port, timeout: 8)
            let result = try await HelmHandshake.connect(
                transport: transport,
                mode: .trusted,
                clientIdentity: identity,
                clientName: deviceName,
                expectedHostId: host.hostKey
            )
            if Task.isCancelled {
                await result.channel.close()
                return
            }
            let channel = result.channel
            self.channel = channel
            self.inputPump = InputPump(channel: channel)
            self.phase = .connected
            self.connectedAt = Date()

            let desiredQuality = quality
            Task { try? await channel.send(.control(.setQuality(desiredQuality))) }

            while !Task.isCancelled {
                let message = try await channel.receiveMessage()
                switch message {
                case .video(let frame):
                    videoSink.enqueue(frame)
                case .control(let control):
                    handle(control)
                case .ping:
                    try? await channel.send(.pong)
                case .input, .pong:
                    break
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            switch phase {
            case .failed, .ended:
                return
            default:
                phase = .failed(friendlyMessage(for: error))
                runTask = nil
            }
        }
    }

    private func handle(_ control: ControlMessage) {
        switch control {
        case .sessionInfo(let info):
            sessionInfo = info
        case .stats(let stats):
            self.stats = stats
        case .notice(let text):
            showNotice(text)
        case .error(let text):
            finish(.failed(text))
        case .disconnect(let reason):
            finish(.ended(reason.isEmpty ? "The Mac ended the session." : reason))
        case .ping(let identifier):
            let channel = channel
            Task { try? await channel?.send(.control(.pong(identifier))) }
        case .pong, .setQuality:
            break
        }
    }

    private func requestQuality(_ newValue: VideoQuality) {
        guard phase == .connected, let channel else { return }
        Task { try? await channel.send(.control(.setQuality(newValue))) }
    }

    private func showNotice(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    private func finish(_ newPhase: Phase) {
        phase = newPhase
        let activeChannel = channel
        channel = nil
        inputPump = nil
        runTask?.cancel()
        runTask = nil
        if let activeChannel {
            Task { await activeChannel.close() }
        }
    }

    private func friendlyMessage(for error: Error) -> String {
        if let protocolError = error as? HelmProtocolError {
            switch protocolError {
            case .remote("client_not_paired"):
                return "This device is no longer paired with \(host.name). Pair again to reconnect."
            case .remote("authentication_failed"):
                return "\(host.name) didn't recognize this device. Pair again to reconnect."
            case .remote(let reason):
                return "\(host.name) refused the connection (\(reason))."
            case .hostKeyMismatch:
                return "The Mac at \(host.endpoint) has a different identity key than the one you paired with."
            case .timeout:
                return "\(host.name) took too long to answer. Check that Helm Host is awake and on the same network."
            default:
                return protocolError.localizedDescription
            }
        }
        if let networkError = error as? NWError {
            switch networkError {
            case .posix(let code) where code == .ECONNREFUSED:
                return "Nothing answered at \(host.endpoint). Make sure Helm Host is running on \(host.name)."
            case .posix(let code) where code == .ETIMEDOUT:
                return "\(host.name) didn't answer in time."
            case .posix(let code) where code == .ENETUNREACH || code == .EHOSTUNREACH:
                return "\(host.name) isn't reachable from this network right now."
            case .dns:
                return "The address for \(host.name) couldn't be found."
            default:
                return networkError.localizedDescription
            }
        }
        return error.localizedDescription
    }
}
