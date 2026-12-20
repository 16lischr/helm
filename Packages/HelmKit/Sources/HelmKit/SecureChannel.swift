import CryptoKit
import Foundation

/// An authenticated, encrypted message channel. Every frame uses
/// ChaCha20-Poly1305 with a per-direction counter nonce. Replays, reordering,
/// tampering and truncation all fail authentication.
public actor SecureChannel {
    private let transport: any FrameTransport
    private let sendKey: SymmetricKey
    private let receiveKey: SymmetricKey
    private let sendAAD: Data
    private let receiveAAD: Data
    private var sendCounter: UInt64 = 0
    private var receiveCounter: UInt64 = 0
    private var closed = false

    init(
        transport: any FrameTransport,
        sendKey: SymmetricKey,
        receiveKey: SymmetricKey,
        sendAAD: Data,
        receiveAAD: Data
    ) {
        self.transport = transport
        self.sendKey = sendKey
        self.receiveKey = receiveKey
        self.sendAAD = sendAAD
        self.receiveAAD = receiveAAD
    }

    public func send(_ plaintext: Data) async throws {
        guard !closed else { throw HelmProtocolError.closed }
        guard plaintext.count <= HelmProtocol.maxFrameSize else {
            throw HelmProtocolError.frameTooLarge(plaintext.count)
        }
        let nonce = Self.nonce(counter: sendCounter)
        sendCounter &+= 1
        let sealed = try ChaChaPoly.seal(plaintext, using: sendKey, nonce: nonce, authenticating: sendAAD)
        var payload = sealed.ciphertext
        payload.append(sealed.tag)
        try await transport.sendFrame(payload)
    }

    public func send(_ message: WireMessage) async throws {
        try await send(try message.encoded())
    }

    public func receive() async throws -> Data {
        guard !closed else { throw HelmProtocolError.closed }
        let payload = try await transport.receiveFrame()
        guard payload.count >= 16 else {
            throw HelmProtocolError.authenticationFailed
        }
        let ciphertext = payload.prefix(payload.count - 16)
        let tag = payload.suffix(16)
        let nonce = Self.nonce(counter: receiveCounter)
        do {
            let box = try ChaChaPoly.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
            let plaintext = try ChaChaPoly.open(box, using: receiveKey, authenticating: receiveAAD)
            receiveCounter &+= 1
            return plaintext
        } catch {
            throw HelmProtocolError.authenticationFailed
        }
    }

    public func receiveMessage() async throws -> WireMessage {
        try WireMessage(decoding: try await receive())
    }

    public func close() {
        guard !closed else { return }
        closed = true
        transport.close()
    }

    private static func nonce(counter: UInt64) -> ChaChaPoly.Nonce {
        var bytes = Data(count: 4)
        bytes.appendUInt64(counter)
        return try! ChaChaPoly.Nonce(data: bytes)
    }
}
