import CryptoKit
import Foundation

/// Anything that can exchange length-prefixed frames, in order.
public protocol FrameTransport: Sendable {
    func sendFrame(_ frame: Data) async throws
    func receiveFrame() async throws -> Data
    func close()
}

public struct ClientHandshakeResult: Sendable {
    public let channel: SecureChannel
    public let hostId: String
    public let hostName: String
}

public struct ServerHandshakeResult: Sendable {
    public let channel: SecureChannel
    public let clientId: String
    public let clientName: String
    public let mode: AuthMode
}

/// Host-side callbacks used during authentication.
public struct HostAuthConfiguration: Sendable {
    public var hostIdentity: Curve25519.Signing.PrivateKey
    public var hostName: String
    /// Returns the currently valid pairing code (normalized or formatted).
    public var pairingCode: @Sendable () -> String
    /// Return false to refuse all new pairings (existing devices can still connect).
    public var pairingOpen: @Sendable () -> Bool
    /// True when `clientId` (standard base64 Ed25519 public key) is in the host's paired list.
    public var isClientPaired: @Sendable (String) -> Bool
    /// Persist a newly paired client. Called only after its pairing proof checks out.
    public var registerClient: @Sendable (String, String) -> Void

    public init(
        hostIdentity: Curve25519.Signing.PrivateKey,
        hostName: String,
        pairingCode: @escaping @Sendable () -> String,
        pairingOpen: @escaping @Sendable () -> Bool,
        isClientPaired: @escaping @Sendable (String) -> Bool,
        registerClient: @escaping @Sendable (String, String) -> Void
    ) {
        self.hostIdentity = hostIdentity
        self.hostName = hostName
        self.pairingCode = pairingCode
        self.pairingOpen = pairingOpen
        self.isClientPaired = isClientPaired
        self.registerClient = registerClient
    }
}

/// The Helm v2 handshake.
///
/// Both sides generate ephemeral X25519 keys. The shared secret is mixed with
/// every handshake field in a transcript hash, then used with HKDF-SHA256 to
/// derive one ChaCha20-Poly1305 key per direction.
///
/// * `pair`: both sides prove knowledge of the pairing code with HMAC-SHA256
///   (the client may also pin the host key from its QR code).
/// * `trusted`: the client signs the transcript with its Ed25519 identity key
///   and the host signs it with its own. Both keys must already be paired.
public enum HelmHandshake {
    private static let transcriptLabel = Data("helm/handshake/v2".utf8)
    private static let pairClientLabel = Data("helm/pair-client/v1".utf8)
    private static let pairHostLabel = Data("helm/pair-host/v1".utf8)
    private static let trustedClientLabel = Data("helm/trusted-client/v1".utf8)
    private static let trustedHostLabel = Data("helm/trusted-host/v1".utf8)

    // MARK: Client

    public static func connect(
        transport: any FrameTransport,
        mode: AuthMode,
        clientIdentity: Curve25519.Signing.PrivateKey,
        clientName: String,
        pairingCode: String? = nil,
        expectedHostId: String? = nil
    ) async throws -> ClientHandshakeResult {
        do {
            return try await connectInner(
                transport: transport,
                mode: mode,
                clientIdentity: clientIdentity,
                clientName: clientName,
                pairingCode: pairingCode,
                expectedHostId: expectedHostId
            )
        } catch {
            transport.close()
            throw error
        }
    }

    private static func connectInner(
        transport: any FrameTransport,
        mode: AuthMode,
        clientIdentity: Curve25519.Signing.PrivateKey,
        clientName: String,
        pairingCode: String? = nil,
        expectedHostId: String? = nil
    ) async throws -> ClientHandshakeResult {
        let ephemeral = Curve25519.KeyAgreement.PrivateKey()
        let nonce = randomBytes(16)
        let cleanName = String(clientName.prefix(64))
        let clientIdData = clientIdentity.publicKey.rawRepresentation
        let clientEphemeralData = ephemeral.publicKey.rawRepresentation

        let hello = ClientHello(
            mode: mode,
            clientId: clientIdData.base64EncodedString(),
            ephemeral: clientEphemeralData.base64EncodedString(),
            nonce: nonce.base64EncodedString(),
            name: cleanName
        )
        try await transport.sendFrame(try encode(hello))

        let serverHello: ServerHello = try await receive(ServerHello.self, from: transport)
        guard serverHello.v == HelmProtocol.version else {
            throw HelmProtocolError.unsupportedVersion(serverHello.v)
        }
        let hostIdData = try decodedKey(serverHello.hostId, byteCount: 32)
        let hostEphemeralData = try decodedKey(serverHello.ephemeral, byteCount: 32)
        let hostNonce = try decodedKey(serverHello.nonce, byteCount: 16)

        if let expectedHostId {
            guard let expected = Data(base64Encoded: expectedHostId), constantTimeEqual(expected, hostIdData) else {
                throw HelmProtocolError.hostKeyMismatch
            }
        }

        let hostEphemeral = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: hostEphemeralData)
        let shared = try ephemeral.sharedSecretFromKeyAgreement(with: hostEphemeral)
        let transcript = makeTranscript(
            clientId: clientIdData,
            clientEphemeral: clientEphemeralData,
            clientNonce: nonce,
            clientName: cleanName,
            mode: mode,
            hostId: hostIdData,
            hostEphemeral: hostEphemeralData,
            hostNonce: hostNonce,
            hostName: serverHello.hostName
        )

        let clientProofData: Data
        let pairKey: SymmetricKey?
        switch mode {
        case .pair:
            guard let code = pairingCode.flatMap(PairingCode.normalize) else {
                throw HelmProtocolError.pairingRejected
            }
            let key = derivePairKey(code: code)
            pairKey = key
            clientProofData = hmac(key, pairClientLabel + transcript)
        case .trusted:
            pairKey = nil
            clientProofData = try clientIdentity.signature(for: trustedClientLabel + transcript)
        }
        try await transport.sendFrame(try encode(AuthProof(proof: clientProofData.base64EncodedString())))

        let serverProof: AuthProof = try await receive(AuthProof.self, from: transport)
        guard let proofData = Data(base64Encoded: serverProof.proof) else {
            throw HelmProtocolError.malformedHello
        }

        switch mode {
        case .pair:
            guard let pairKey else { throw HelmProtocolError.pairingRejected }
            let message = pairHostLabel + transcript
            guard hmacMatches(proofData, expected: hmac(pairKey, message), key: pairKey, message: message) else {
                throw HelmProtocolError.pairingRejected
            }
        case .trusted:
            guard let hostKey = try? Curve25519.Signing.PublicKey(rawRepresentation: hostIdData),
                  hostKey.isValidSignature(proofData, for: trustedHostLabel + transcript) else {
                throw HelmProtocolError.hostKeyMismatch
            }
        }

        let keys = deriveSessionKeys(shared: shared, transcript: transcript)
        let channel = SecureChannel(
            transport: transport,
            sendKey: keys.clientToHost,
            receiveKey: keys.hostToClient,
            sendAAD: Data("c2h".utf8),
            receiveAAD: Data("h2c".utf8)
        )
        return ClientHandshakeResult(
            channel: channel,
            hostId: hostIdData.base64EncodedString(),
            hostName: serverHello.hostName
        )
    }

    // MARK: Host

    public static func accept(
        transport: any FrameTransport,
        configuration: HostAuthConfiguration
    ) async throws -> ServerHandshakeResult {
        let hello: ClientHello
        do {
            hello = try await receive(ClientHello.self, from: transport)
        } catch {
            try? await sendError("malformed_hello", over: transport)
            throw error
        }

        guard hello.v == HelmProtocol.version else {
            try? await sendError("unsupported_version", over: transport)
            throw HelmProtocolError.unsupportedVersion(hello.v)
        }

        let clientIdData: Data
        let clientEphemeralData: Data
        let clientNonce: Data
        do {
            clientIdData = try decodedKey(hello.clientId, byteCount: 32)
            clientEphemeralData = try decodedKey(hello.ephemeral, byteCount: 32)
            clientNonce = try decodedKey(hello.nonce, byteCount: 16)
            guard hello.name.count <= 64 else { throw HelmProtocolError.malformedHello }
        } catch {
            try? await sendError("malformed_hello", over: transport)
            throw HelmProtocolError.malformedHello
        }

        let normalizedCode: String?
        switch hello.mode {
        case .pair:
            guard configuration.pairingOpen(), let code = PairingCode.normalize(configuration.pairingCode()) else {
                try? await sendError("pairing_closed", over: transport)
                throw HelmProtocolError.pairingClosed
            }
            normalizedCode = code
        case .trusted:
            guard configuration.isClientPaired(hello.clientId) else {
                try? await sendError("client_not_paired", over: transport)
                throw HelmProtocolError.clientNotPaired
            }
            normalizedCode = nil
        }

        let ephemeral = Curve25519.KeyAgreement.PrivateKey()
        let nonce = randomBytes(16)
        let hostIdData = configuration.hostIdentity.publicKey.rawRepresentation
        let hostEphemeralData = ephemeral.publicKey.rawRepresentation
        let hostName = String(configuration.hostName.prefix(64))

        let serverHello = ServerHello(
            ephemeral: hostEphemeralData.base64EncodedString(),
            nonce: nonce.base64EncodedString(),
            hostId: hostIdData.base64EncodedString(),
            hostName: hostName
        )
        try await transport.sendFrame(try encode(serverHello))

        let clientEphemeral = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: clientEphemeralData)
        let shared = try ephemeral.sharedSecretFromKeyAgreement(with: clientEphemeral)
        let transcript = makeTranscript(
            clientId: clientIdData,
            clientEphemeral: clientEphemeralData,
            clientNonce: clientNonce,
            clientName: hello.name,
            mode: hello.mode,
            hostId: hostIdData,
            hostEphemeral: hostEphemeralData,
            hostNonce: nonce,
            hostName: hostName
        )

        let clientProof: AuthProof
        do {
            clientProof = try await receive(AuthProof.self, from: transport)
        } catch {
            throw HelmProtocolError.malformedHello
        }
        guard let clientProofData = Data(base64Encoded: clientProof.proof) else {
            try? await sendError("malformed_proof", over: transport)
            throw HelmProtocolError.malformedHello
        }

        let serverProofData: Data
        switch hello.mode {
        case .pair:
            let pairKey = derivePairKey(code: normalizedCode ?? "")
            let message = pairClientLabel + transcript
            guard hmacMatches(clientProofData, expected: hmac(pairKey, message), key: pairKey, message: message) else {
                try? await sendError("pairing_rejected", over: transport)
                throw HelmProtocolError.pairingRejected
            }
            configuration.registerClient(hello.clientId, hello.name)
            serverProofData = hmac(pairKey, pairHostLabel + transcript)
        case .trusted:
            guard let clientKey = try? Curve25519.Signing.PublicKey(rawRepresentation: clientIdData),
                  clientKey.isValidSignature(clientProofData, for: trustedClientLabel + transcript) else {
                try? await sendError("authentication_failed", over: transport)
                throw HelmProtocolError.authenticationFailed
            }
            guard let signature = try? configuration.hostIdentity.signature(for: trustedHostLabel + transcript) else {
                try? await sendError("host_signing_failed", over: transport)
                throw HelmProtocolError.authenticationFailed
            }
            serverProofData = signature
        }

        try await transport.sendFrame(try encode(AuthProof(proof: serverProofData.base64EncodedString())))

        let keys = deriveSessionKeys(shared: shared, transcript: transcript)
        let channel = SecureChannel(
            transport: transport,
            sendKey: keys.hostToClient,
            receiveKey: keys.clientToHost,
            sendAAD: Data("h2c".utf8),
            receiveAAD: Data("c2h".utf8)
        )
        return ServerHandshakeResult(
            channel: channel,
            clientId: hello.clientId,
            clientName: hello.name,
            mode: hello.mode
        )
    }

    // MARK: Crypto helpers

    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        try JSONEncoder().encode(value)
    }

    private static func receive<T: Decodable>(_ type: T.Type, from transport: any FrameTransport) async throws -> T {
        let data = try await transport.receiveFrame()
        guard data.count <= HelmProtocol.maxHandshakeSize else {
            throw HelmProtocolError.malformedHello
        }
        if let remote = try? JSONDecoder().decode(HandshakeError.self, from: data) {
            throw HelmProtocolError.remote(remote.error)
        }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw HelmProtocolError.malformedHello
        }
    }

    private static func sendError(_ code: String, over transport: any FrameTransport) async throws {
        try await transport.sendFrame(try encode(HandshakeError(error: code)))
    }

    private static func randomBytes(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        var data = Data(count: count)
        for index in 0..<count {
            data[index] = UInt8.random(in: 0...255, using: &generator)
        }
        return data
    }

    private static func decodedKey(_ string: String, byteCount: Int) throws -> Data {
        guard let data = Data(base64Encoded: string), data.count == byteCount else {
            throw HelmProtocolError.malformedHello
        }
        return data
    }

    private static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var difference: UInt8 = 0
        for (a, b) in zip(lhs, rhs) {
            difference |= a ^ b
        }
        return difference == 0
    }

    private static func makeTranscript(
        clientId: Data,
        clientEphemeral: Data,
        clientNonce: Data,
        clientName: String,
        mode: AuthMode,
        hostId: Data,
        hostEphemeral: Data,
        hostNonce: Data,
        hostName: String
    ) -> Data {
        var builder = TranscriptBuilder(label: transcriptLabel)
        builder.add(clientId)
        builder.add(clientEphemeral)
        builder.add(clientNonce)
        builder.add(Data(mode.rawValue.utf8))
        builder.add(Data(clientName.utf8))
        builder.add(hostId)
        builder.add(hostEphemeral)
        builder.add(hostNonce)
        builder.add(Data(hostName.utf8))
        return builder.digest
    }

    private static func derivePairKey(code: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(code.utf8)),
            salt: Data("helm/pair-key/v1".utf8),
            info: Data("pair".utf8),
            outputByteCount: 32
        )
    }

    private static func hmac(_ key: SymmetricKey, _ message: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: message, using: key))
    }

    private static func hmacMatches(_ candidate: Data, expected: Data, key: SymmetricKey, message: Data) -> Bool {
        guard candidate.count == expected.count else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(candidate, authenticating: message, using: key)
    }

    private static func deriveSessionKeys(
        shared: SharedSecret,
        transcript: Data
    ) -> (clientToHost: SymmetricKey, hostToClient: SymmetricKey) {
        let sharedData = shared.withUnsafeBytes { Data($0) }
        let sessionKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: sharedData),
            salt: transcript,
            info: Data("helm/session/v1".utf8),
            outputByteCount: 32
        )
        let clientToHost = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: sessionKey,
            salt: Data(),
            info: Data("helm/c2h/v1".utf8),
            outputByteCount: 32
        )
        let hostToClient = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: sessionKey,
            salt: Data(),
            info: Data("helm/h2c/v1".utf8),
            outputByteCount: 32
        )
        return (clientToHost, hostToClient)
    }
}

private struct TranscriptBuilder {
    private var data: Data

    init(label: Data) {
        self.data = label
    }

    mutating func add(_ field: Data) {
        data.appendUInt32(UInt32(clamping: field.count))
        data.append(field)
    }

    var digest: Data {
        Data(SHA256.hash(data: data))
    }
}
