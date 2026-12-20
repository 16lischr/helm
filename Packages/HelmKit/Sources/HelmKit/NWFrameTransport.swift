import Foundation
import Network

/// A TCP frame transport built on Network.framework. Frames are prefixed with
/// a big-endian UInt32 length. Encryption is provided by `SecureChannel`.
public actor NWFrameTransport: FrameTransport {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private var receiveBuffer = Data()

    public init(connection: NWConnection) {
        self.connection = connection
        self.queue = DispatchQueue(label: "studio.helm.transport")
    }

    /// Opens a TCP connection and waits until it is ready.
    public static func connect(host: String, port: UInt16, timeout: TimeInterval = 8) async throws -> NWFrameTransport {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw HelmProtocolError.invalidFrame("invalid port \(port)")
        }
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        let parameters = NWParameters(tls: nil, tcp: tcp)
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: parameters)
        let transport = NWFrameTransport(connection: connection)
        try await transport.start(timeout: timeout)
        return transport
    }

    public func start(timeout: TimeInterval = 8) async throws {
        let connection = self.connection
        let queue = self.queue
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let gate = StartGate()
            connection.stateUpdateHandler = { state in
                guard !gate.resumed else { return }
                switch state {
                case .ready:
                    gate.resumed = true
                    connection.stateUpdateHandler = nil
                    continuation.resume()
                case .failed(let error):
                    gate.resumed = true
                    continuation.resume(throwing: error)
                case .waiting(let error):
                    gate.resumed = true
                    connection.cancel()
                    continuation.resume(throwing: error)
                case .cancelled:
                    gate.resumed = true
                    continuation.resume(throwing: HelmProtocolError.closed)
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) {
                guard !gate.resumed else { return }
                gate.resumed = true
                connection.cancel()
                continuation.resume(throwing: HelmProtocolError.timeout(timeout))
            }
        }
    }

    public func sendFrame(_ frame: Data) async throws {
        guard frame.count <= HelmProtocol.maxFrameSize else {
            throw HelmProtocolError.frameTooLarge(frame.count)
        }
        var packet = Data(capacity: 4 + frame.count)
        packet.appendUInt32(UInt32(frame.count))
        packet.append(frame)
        let connection = self.connection
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: packet, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            })
        }
    }

    public func receiveFrame() async throws -> Data {
        let header = try await readExactly(4)
        let length = Int(header.readUInt32(at: 0))
        guard length <= HelmProtocol.maxFrameSize else {
            throw HelmProtocolError.frameTooLarge(length)
        }
        guard length > 0 else { return Data() }
        return try await readExactly(length)
    }

    public nonisolated func close() {
        connection.cancel()
    }

    /// Reads exactly `count` bytes, keeping any bytes that arrived beyond the
    /// requested length buffered for the next call. This matters because a
    /// single TCP read often returns a frame's header and body together.
    private func readExactly(_ count: Int) async throws -> Data {
        while receiveBuffer.count < count {
            let chunk = try await receiveChunk()
            if let data = chunk.data, !data.isEmpty {
                receiveBuffer.append(data)
            } else if chunk.complete {
                throw HelmProtocolError.closed
            }
        }
        let result = Data(receiveBuffer.prefix(count))
        receiveBuffer = Data(receiveBuffer.dropFirst(count))
        return result
    }

    private func receiveChunk() async throws -> (data: Data?, complete: Bool) {
        let connection = self.connection
        return try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { data, _, isComplete, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: (data, isComplete))
                }
            }
        }
    }
}

/// Guards the start continuation. Every access happens on the transport's serial queue.
private final class StartGate: @unchecked Sendable {
    var resumed = false
}
