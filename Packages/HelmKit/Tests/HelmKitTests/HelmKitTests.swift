import CryptoKit
import Foundation
import Network
import Testing
@testable import HelmKit

/// An in-memory, bidirectional frame transport for exercising the handshake
/// and secure channel without opening sockets.
final class MemoryTransport: FrameTransport, @unchecked Sendable {
    private enum Pop {
        case frame(Data)
        case empty
        case closed
    }

    private let lock = NSLock()
    private var inbox: [Data] = []
    private var sent: [Data] = []
    private var peer: MemoryTransport?
    private var closed = false

    func setPeer(_ peer: MemoryTransport) {
        lock.withLock { self.peer = peer }
    }

    func sendFrame(_ frame: Data) async throws {
        let destination: MemoryTransport? = lock.withLock {
            guard !closed else { return nil }
            sent.append(frame)
            return peer
        }
        guard let destination else { throw HelmProtocolError.closed }
        destination.deliver(frame)
    }

    private func deliver(_ frame: Data) {
        lock.withLock {
            if !closed { inbox.append(frame) }
        }
    }

    func lastSentFrame() -> Data? {
        lock.withLock { sent.last }
    }

    func clearInbox() {
        lock.withLock { inbox.removeAll() }
    }

    func receiveFrame() async throws -> Data {
        while true {
            switch pop() {
            case .frame(let frame):
                return frame
            case .closed:
                throw HelmProtocolError.closed
            case .empty:
                try await Task.sleep(for: .milliseconds(1))
            }
        }
    }

    private func pop() -> Pop {
        lock.withLock {
            if !inbox.isEmpty {
                return .frame(inbox.removeFirst())
            }
            return closed ? .closed : .empty
        }
    }

    func close() {
        let peer: MemoryTransport? = lock.withLock {
            guard !closed else { return nil }
            closed = true
            inbox.removeAll()
            return self.peer
        }
        // Like a TCP FIN: the other end sees the stream close too.
        peer?.closeFromRemote()
    }

    private func closeFromRemote() {
        lock.withLock {
            closed = true
            inbox.removeAll()
        }
    }
}

private func pair() async -> (MemoryTransport, MemoryTransport) {
    let client = MemoryTransport()
    let host = MemoryTransport()
    await client.setPeer(host)
    await host.setPeer(client)
    return (client, host)
}

private let testCode = "ABCD-EFGH-JKMN"



private func testConfig(
    hostIdentity: Curve25519.Signing.PrivateKey,
    pairingCode: String = testCode,
    paired: Set<String> = [],
    onPair: (@Sendable (String, String) -> Void)? = nil
) -> HostAuthConfiguration {
    HostAuthConfiguration(
        hostIdentity: hostIdentity,
        hostName: "Test Mac",
        pairingCode: { pairingCode },
        pairingOpen: { true },
        isClientPaired: { paired.contains($0) },
        registerClient: { id, name in onPair?(id, name) }
    )
}

@Suite("Pairing and trusted sessions")
struct HandshakeTests {
    @Test("Pairing authenticates both sides and derives a working encrypted channel")
    func pairAndExchange() async throws {
        let (clientTransport, hostTransport) = await pair()
        let hostIdentity = Curve25519.Signing.PrivateKey()
        let clientIdentity = Curve25519.Signing.PrivateKey()
        let hostId = hostIdentity.publicKey.rawRepresentation.base64EncodedString()

        let hostTask = Task {
            try await HelmHandshake.accept(
                transport: hostTransport,
                configuration: testConfig(hostIdentity: hostIdentity)
            )
        }
        let clientResult = try await HelmHandshake.connect(
            transport: clientTransport,
            mode: .pair,
            clientIdentity: clientIdentity,
            clientName: "Test iPhone",
            pairingCode: testCode,
            expectedHostId: hostId
        )
        let hostResult = try await hostTask.value

        #expect(clientResult.hostId == hostId)
        #expect(clientResult.hostName == "Test Mac")
        #expect(hostResult.clientId == clientIdentity.publicKey.rawRepresentation.base64EncodedString())
        #expect(hostResult.clientName == "Test iPhone")
        #expect(hostResult.mode == .pair)

        // Client -> host
        try await clientResult.channel.send(.control(.ping(42)))
        #expect(try await hostResult.channel.receiveMessage() == .control(.ping(42)))
        // Host -> client
        try await hostResult.channel.send(.control(.pong(42)))
        #expect(try await clientResult.channel.receiveMessage() == .control(.pong(42)))
    }

    @Test("A wrong pairing code is rejected")
    func wrongCodeRejected() async throws {
        let (clientTransport, hostTransport) = await pair()
        let hostIdentity = Curve25519.Signing.PrivateKey()
        let clientIdentity = Curve25519.Signing.PrivateKey()

        let hostTask = Task {
            try await HelmHandshake.accept(transport: hostTransport, configuration: testConfig(hostIdentity: hostIdentity))
        }
        await #expect(throws: HelmProtocolError.remote("pairing_rejected")) {
            _ = try await HelmHandshake.connect(
                transport: clientTransport,
                mode: .pair,
                clientIdentity: clientIdentity,
                clientName: "Intruder",
                pairingCode: "ABCD-EFGH-JKMP"
            )
        }
        await #expect(throws: HelmProtocolError.pairingRejected) {
            _ = try await hostTask.value
        }
    }

    @Test("A QR-pinned host key mismatch aborts before authentication")
    func pinnedHostMismatch() async throws {
        let (clientTransport, hostTransport) = await pair()
        let hostIdentity = Curve25519.Signing.PrivateKey()
        let otherHost = Curve25519.Signing.PrivateKey()
        let clientIdentity = Curve25519.Signing.PrivateKey()

        let hostTask = Task {
            try? await HelmHandshake.accept(transport: hostTransport, configuration: testConfig(hostIdentity: hostIdentity))
        }
        await #expect(throws: HelmProtocolError.hostKeyMismatch) {
            _ = try await HelmHandshake.connect(
                transport: clientTransport,
                mode: .pair,
                clientIdentity: clientIdentity,
                clientName: "Test iPhone",
                pairingCode: testCode,
                expectedHostId: otherHost.publicKey.rawRepresentation.base64EncodedString()
            )
        }
        _ = await hostTask.value
    }

    @Test("Trusted reconnect works only for a paired client and the pinned host")
    func trustedReconnect() async throws {
        let (clientTransport, hostTransport) = await pair()
        let hostIdentity = Curve25519.Signing.PrivateKey()
        let clientIdentity = Curve25519.Signing.PrivateKey()
        let clientId = clientIdentity.publicKey.rawRepresentation.base64EncodedString()
        let hostId = hostIdentity.publicKey.rawRepresentation.base64EncodedString()

        let hostTask = Task {
            try await HelmHandshake.accept(
                transport: hostTransport,
                configuration: testConfig(hostIdentity: hostIdentity, paired: [clientId])
            )
        }
        let connected = try await HelmHandshake.connect(
            transport: clientTransport,
            mode: .trusted,
            clientIdentity: clientIdentity,
            clientName: "Test iPhone",
            expectedHostId: hostId
        )
        let accepted = try await hostTask.value
        #expect(accepted.mode == .trusted)

        try await accepted.channel.send(.ping)
        #expect(try await connected.channel.receiveMessage() == .ping)
    }

    @Test("An unpaired client cannot use trusted mode")
    func unpairedTrustedClientRejected() async throws {
        let (clientTransport, hostTransport) = await pair()
        let hostIdentity = Curve25519.Signing.PrivateKey()
        let clientIdentity = Curve25519.Signing.PrivateKey()
        let hostId = hostIdentity.publicKey.rawRepresentation.base64EncodedString()

        let hostTask = Task {
            try await HelmHandshake.accept(transport: hostTransport, configuration: testConfig(hostIdentity: hostIdentity))
        }
        await #expect(throws: HelmProtocolError.remote("client_not_paired")) {
            _ = try await HelmHandshake.connect(
                transport: clientTransport,
                mode: .trusted,
                clientIdentity: clientIdentity,
                clientName: "Stranger",
                expectedHostId: hostId
            )
        }
        await #expect(throws: HelmProtocolError.clientNotPaired) {
            _ = try await hostTask.value
        }
    }

    @Test("Pairing can be closed by the host")
    func pairingClosed() async throws {
        let (clientTransport, hostTransport) = await pair()
        let hostIdentity = Curve25519.Signing.PrivateKey()
        let clientIdentity = Curve25519.Signing.PrivateKey()
        let config = HostAuthConfiguration(
            hostIdentity: hostIdentity,
            hostName: "Test Mac",
            pairingCode: { testCode },
            pairingOpen: { false },
            isClientPaired: { _ in false },
            registerClient: { _, _ in }
        )
        let hostTask = Task {
            try await HelmHandshake.accept(transport: hostTransport, configuration: config)
        }
        await #expect(throws: HelmProtocolError.remote("pairing_closed")) {
            _ = try await HelmHandshake.connect(
                transport: clientTransport,
                mode: .pair,
                clientIdentity: clientIdentity,
                clientName: "Test iPhone",
                pairingCode: testCode
            )
        }
        await #expect(throws: HelmProtocolError.pairingClosed) {
            _ = try await hostTask.value
        }
    }
}

@Suite("Secure channel")
struct SecureChannelTests {
    @Test("Tampered ciphertext is rejected")
    func tamperRejected() async throws {
        let (clientTransport, hostTransport) = await pair()
        let hostIdentity = Curve25519.Signing.PrivateKey()
        let clientIdentity = Curve25519.Signing.PrivateKey()

        let hostTask = Task {
            try await HelmHandshake.accept(transport: hostTransport, configuration: testConfig(hostIdentity: hostIdentity))
        }
        let client = try await HelmHandshake.connect(
            transport: clientTransport,
            mode: .pair,
            clientIdentity: clientIdentity,
            clientName: "Test iPad",
            pairingCode: testCode
        )
        let host = try await hostTask.value
        // Encrypt a valid message, flip a bit, and deliver the corrupted copy instead.
        try await client.channel.send(.ping)
        var tampered = try #require(await clientTransport.lastSentFrame())
        await hostTransport.clearInbox()
        tampered[tampered.startIndex] ^= 0xFF
        try await clientTransport.sendFrame(tampered)
        await #expect(throws: HelmProtocolError.authenticationFailed) {
            _ = try await host.channel.receive()
        }
    }

    @Test("Wire messages round-trip")
    func wireRoundTrip() throws {
        let frame = VideoFrame(isKeyframe: true, width: 2560, height: 1600, data: Data([0, 0, 0, 4, 0x65, 0x11, 0x22, 0x33]))
        let messages: [WireMessage] = [
            .video(frame),
            .control(.sessionInfo(SessionInfo(hostName: "Mac", displayName: "Built-in", pixelWidth: 2560, pixelHeight: 1600, pointWidth: 1280, pointHeight: 800))),
            .control(.stats(SessionStats(fps: 59.8, megabitsPerSecond: 8.2))),
            .control(.setQuality(.balanced)),
            .control(.ping(7)),
            .control(.pong(7)),
            .input(.pointerMove(dx: 12.5, dy: -4, modifiers: [.option])),
            .input(.mouseDown(button: .left, modifiers: [])),
            .input(.mouseUp(button: .left, modifiers: [])),
            .input(.click(button: .right, count: 2, modifiers: [.command])),
            .input(.key(code: 36, modifiers: [.command, .shift])),
            .input(.text("Hello, Helm ⛵️")),
            .input(.scroll(dx: 0, dy: -24, modifiers: [])),
            .ping,
            .pong
        ]
        for message in messages {
            let decoded = try WireMessage(decoding: try message.encoded())
            #expect(decoded == message)
        }
    }
}

@Suite("Pairing links and codes")
struct PairingTests {
    @Test("Pairing link round-trips")
    func pairingLink() throws {
        let info = PairingInfo(
            host: "192.168.1.13",
            port: 4356,
            key: "abc_def-123",
            code: testCode,
            name: "Christian's MacBook Pro"
        )
        let link = info.pairingLink
        #expect(link.hasPrefix("helm://pair?"))
        let decoded = try #require(PairingInfo(pairingLink: link))
        #expect(decoded.host == info.host)
        #expect(decoded.port == info.port)
        #expect(decoded.key == info.key)
        #expect(decoded.name == info.name)
        #expect(decoded.code == "ABCDEFGHJKMN")
    }

    @Test("Pairing code normalization")
    func codeNormalization() {
        #expect(PairingCode.normalize("abcd efgh jkmn") == "ABCDEFGHJKMN")
        #expect(PairingCode.normalize("ABCD-EFGH-JKMN") == "ABCDEFGHJKMN")
        #expect(PairingCode.normalize("ABCD-EFGH-JKM") == nil)
        #expect(PairingCode.normalize("ABCD-EFGH-JKM0") == nil)
        let generated = PairingCode.generate()
        #expect(PairingCode.normalize(generated) == generated)
        #expect(PairingCode.generate() != PairingCode.generate())
    }

    @Test("Manual pairing link without host key parses")
    func manualLink() throws {
        let decoded = try #require(PairingInfo(pairingLink: "helm://pair?host=127.0.0.1&port=4356&code=ABCD-EFGH-JKMN&name=Mac"))
        #expect(decoded.host == "127.0.0.1")
        #expect(decoded.key == nil)
        #expect(decoded.code == "ABCDEFGHJKMN")
        #expect(PairingInfo(pairingLink: "https://example.com") == nil)
    }
}


@Suite("Network transport")
struct NetworkTransportTests {
    private final class ReadyGate: @unchecked Sendable {
        private let lock = NSLock()
        private var resumed = false
        func take() -> Bool {
            lock.withLock {
                if resumed { return false }
                resumed = true
                return true
            }
        }
    }

    @Test("Pairing, encrypted ping/pong over real TCP on localhost")
    func realTCPRoundTrip() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        let queue = DispatchQueue(label: "test.helm.listener")
        let hostIdentity = Curve25519.Signing.PrivateKey()
        let clientIdentity = Curve25519.Signing.PrivateKey()
        let gate = ReadyGate()

        listener.newConnectionHandler = { connection in
            let transport = NWFrameTransport(connection: connection)
            Task {
                do {
                    try await transport.start(timeout: 5)
                    let result = try await HelmHandshake.accept(
                        transport: transport,
                        configuration: HostAuthConfiguration(
                            hostIdentity: hostIdentity,
                            hostName: "Loopback Mac",
                            pairingCode: { testCode },
                            pairingOpen: { true },
                            isClientPaired: { _ in false },
                            registerClient: { _, _ in }
                        )
                    )
                    let ping = try await result.channel.receiveMessage()
                    if ping == .control(.ping(7)) {
                        try await result.channel.send(.control(.pong(7)))
                    }
                    await result.channel.close()
                } catch {
                    transport.close()
                }
            }
        }

        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if gate.take() {
                        let value = listener.port?.rawValue ?? 0
                        continuation.resume(returning: value)
                    }
                case .failed(let error):
                    if gate.take() { continuation.resume(throwing: error) }
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
        defer { listener.cancel() }

        let transport = try await NWFrameTransport.connect(host: "127.0.0.1", port: port, timeout: 5)
        let client = try await HelmHandshake.connect(
            transport: transport,
            mode: .pair,
            clientIdentity: clientIdentity,
            clientName: "Loopback iPhone",
            pairingCode: testCode
        )
        #expect(client.hostName == "Loopback Mac")
        try await client.channel.send(.control(.ping(7)))
        #expect(try await client.channel.receiveMessage() == .control(.pong(7)))
        await client.channel.close()
    }
}
