import Foundation

/// Constants shared by the Helm host and client.
public enum HelmProtocol {
    public static let version = 2
    /// HELM on a phone keypad is 4356.
    public static let defaultPort: UInt16 = 4356
    public static let maxFrameSize = 24 * 1024 * 1024
    public static let maxHandshakeSize = 64 * 1024
    public static let serviceType = "_helm._tcp"
    public static let urlScheme = "helm"
    public static let pairHost = "pair"
}

public enum AuthMode: String, Codable, Sendable {
    /// Authenticate with the pairing code, then remember both identities.
    case pair
    /// Both sides already know and pin each other's public keys.
    case trusted
}

public struct ClientHello: Codable, Equatable, Sendable {
    public var v: Int
    public var mode: AuthMode
    public var clientId: String
    public var ephemeral: String
    public var nonce: String
    public var name: String

    public init(v: Int = HelmProtocol.version, mode: AuthMode, clientId: String, ephemeral: String, nonce: String, name: String) {
        self.v = v
        self.mode = mode
        self.clientId = clientId
        self.ephemeral = ephemeral
        self.nonce = nonce
        self.name = name
    }
}

public struct ServerHello: Codable, Equatable, Sendable {
    public var v: Int
    public var ephemeral: String
    public var nonce: String
    public var hostId: String
    public var hostName: String

    public init(v: Int = HelmProtocol.version, ephemeral: String, nonce: String, hostId: String, hostName: String) {
        self.v = v
        self.ephemeral = ephemeral
        self.nonce = nonce
        self.hostId = hostId
        self.hostName = hostName
    }
}

public struct AuthProof: Codable, Equatable, Sendable {
    public var proof: String

    public init(proof: String) {
        self.proof = proof
    }
}

public struct HandshakeError: Codable, Equatable, Sendable {
    public var error: String

    public init(error: String) {
        self.error = error
    }
}

public enum HelmProtocolError: Error, LocalizedError, Equatable, Sendable {
    case closed
    case frameTooLarge(Int)
    case invalidFrame(String)
    case unsupportedVersion(Int)
    case malformedHello
    case remote(String)
    case hostKeyMismatch
    case pairingRejected
    case clientNotPaired
    case pairingClosed
    case authenticationFailed
    case timeout(TimeInterval)

    public var errorDescription: String? {
        switch self {
        case .closed: "The connection was closed."
        case .frameTooLarge(let size): "A frame was too large (\(size) bytes)."
        case .invalidFrame(let detail): "Invalid frame: \(detail)"
        case .unsupportedVersion(let version): "Unsupported protocol version \(version)."
        case .malformedHello: "The secure handshake was malformed."
        case .remote(let reason): "The other side refused the connection: \(reason)."
        case .hostKeyMismatch: "That Mac's identity key does not match the one you paired with."
        case .pairingRejected: "The pairing code was not accepted."
        case .clientNotPaired: "This device is not paired with that Mac anymore."
        case .pairingClosed: "That Mac is not accepting new pairings right now."
        case .authenticationFailed: "A message failed its integrity check."
        case .timeout(let seconds): "The connection timed out after \(Int(seconds)) seconds."
        }
    }
}

// MARK: - Pairing links

/// Everything a client needs to pair with a host. Encoded into the QR code and
/// accepted as a pasted `helm://pair?...` link.
public struct PairingInfo: Codable, Equatable, Sendable {
    /// Host name or IP address reachable from the client.
    public var host: String
    public var port: Int
    /// Base64url (unpadded) Ed25519 public key of the host. Optional for manual entry.
    public var key: String?
    public var code: String
    public var name: String

    public init(host: String, port: Int = Int(HelmProtocol.defaultPort), key: String? = nil, code: String, name: String) {
        self.host = host
        self.port = port
        self.key = key
        self.code = code
        self.name = name
    }

    public var pairingURL: URL? {
        var components = URLComponents()
        components.scheme = HelmProtocol.urlScheme
        components.host = HelmProtocol.pairHost
        var items = [
            URLQueryItem(name: "host", value: host),
            URLQueryItem(name: "port", value: String(port))
        ]
        if let key { items.append(URLQueryItem(name: "key", value: key)) }
        items.append(URLQueryItem(name: "code", value: code))
        items.append(URLQueryItem(name: "name", value: name))
        components.queryItems = items
        return components.url
    }

    public var pairingLink: String {
        pairingURL?.absoluteString ?? ""
    }

    public init?(pairingLink: String) {
        let trimmed = pairingLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == HelmProtocol.urlScheme,
              components.host?.lowercased() == HelmProtocol.pairHost else {
            return nil
        }
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).compactMap { item -> (String, String)? in
            guard let value = item.value else { return nil }
            return (item.name.lowercased(), value)
        })
        guard let host = query["host"], !host.isEmpty,
              let rawCode = query["code"],
              let normalized = PairingCode.normalize(rawCode) else {
            return nil
        }
        let port = query["port"].flatMap(Int.init) ?? Int(HelmProtocol.defaultPort)
        guard (1...65535).contains(port) else { return nil }
        self.init(
            host: host,
            port: port,
            key: query["key"],
            code: normalized,
            name: query["name"] ?? host
        )
    }
}

/// Human-friendly, high-entropy pairing codes.
///
/// 12 symbols from a 30-character alphabet give roughly 59 bits of entropy.
/// Combined with a host that only accepts pairings while its window is open,
/// that is far beyond what someone can guess on a LAN.
public enum PairingCode {
    public static let alphabet = Array("23456789ABCDEFGHJKMNPQRSTVWXYZ")
    public static let symbolCount = 12

    public static func generate() -> String {
        var generator = SystemRandomNumberGenerator()
        var symbols: [Character] = []
        symbols.reserveCapacity(symbolCount)
        // Rejection sampling keeps every symbol uniformly distributed.
        let limit = UInt8(256 - (256 % alphabet.count))
        while symbols.count < symbolCount {
            let byte = UInt8.random(in: 0...255, using: &generator)
            guard byte < limit else { continue }
            symbols.append(alphabet[Int(byte) % alphabet.count])
        }
        return String(symbols)
    }

    /// Uppercases, removes separators and verifies the code uses the Helm alphabet.
    public static func normalize(_ raw: String) -> String? {
        let cleaned = String(raw.uppercased().filter { $0.isLetter || $0.isNumber })
        guard cleaned.count == symbolCount, cleaned.allSatisfy({ alphabet.contains($0) }) else {
            return nil
        }
        return cleaned
    }

    public static func formatted(_ normalized: String) -> String {
        stride(from: 0, to: normalized.count, by: 4).map { offset -> String in
            let start = normalized.index(normalized.startIndex, offsetBy: offset)
            let end = normalized.index(start, offsetBy: min(4, normalized.count - offset))
            return String(normalized[start..<end])
        }.joined(separator: "-")
    }
}

// MARK: - Base64url helpers

public enum Base64URL {
    public static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func decode(_ string: String) -> Data? {
        var value = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = value.count % 4
        if remainder > 0 {
            value += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: value)
    }
}

// MARK: - Session control

public struct SessionInfo: Codable, Equatable, Sendable {
    public var hostName: String
    public var displayName: String
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var pointWidth: Double
    public var pointHeight: Double

    public init(hostName: String, displayName: String, pixelWidth: Int, pixelHeight: Int, pointWidth: Double, pointHeight: Double) {
        self.hostName = hostName
        self.displayName = displayName
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.pointWidth = pointWidth
        self.pointHeight = pointHeight
    }
}

public struct SessionStats: Codable, Equatable, Sendable {
    public var fps: Double
    public var megabitsPerSecond: Double

    public init(fps: Double, megabitsPerSecond: Double) {
        self.fps = fps
        self.megabitsPerSecond = megabitsPerSecond
    }
}

public enum VideoQuality: String, Codable, Sendable, CaseIterable, Identifiable {
    case dataSaver
    case balanced
    case sharp

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dataSaver: "Data saver"
        case .balanced: "Balanced"
        case .sharp: "Sharp"
        }
    }

    public var detail: String {
        switch self {
        case .dataSaver: "2.5 Mbps · 24 fps · 1600 px"
        case .balanced: "6 Mbps · 30 fps · 2560 px"
        case .sharp: "12 Mbps · 60 fps · full width"
        }
    }

    public var bitrate: Int {
        switch self {
        case .dataSaver: 2_500_000
        case .balanced: 6_000_000
        case .sharp: 12_000_000
        }
    }

    public var frameRate: Int {
        switch self {
        case .dataSaver: 24
        case .balanced: 30
        case .sharp: 60
        }
    }

    /// Maximum encoded width in pixels. The host preserves the display aspect ratio.
    public var maxDimension: Int {
        switch self {
        case .dataSaver: 1600
        case .balanced: 2560
        case .sharp: 3456
        }
    }
}

public enum ControlMessage: Codable, Equatable, Sendable {
    case sessionInfo(SessionInfo)
    case ping(UInt64)
    case pong(UInt64)
    case stats(SessionStats)
    case setQuality(VideoQuality)
    case notice(String)
    case error(String)
    case disconnect(String)
}

// MARK: - Input

public struct KeyModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let command = KeyModifiers(rawValue: 1 << 0)
    public static let control = KeyModifiers(rawValue: 1 << 1)
    public static let option = KeyModifiers(rawValue: 1 << 2)
    public static let shift = KeyModifiers(rawValue: 1 << 3)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.rawValue = try container.decode(UInt8.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum PointerButton: String, Codable, Sendable {
    case left
    case right
}

public enum InputEvent: Codable, Equatable, Sendable {
    /// Moves the pointer relative to its current position. `dx`/`dy` are touch
    /// deltas in points — never absolute coordinates. The host scales them and
    /// turns them into a drag while a mouse button is held.
    case pointerMove(dx: Double, dy: Double, modifiers: KeyModifiers)
    /// Presses a button at the pointer's current location.
    case mouseDown(button: PointerButton, modifiers: KeyModifiers)
    /// Releases a button at the pointer's current location.
    case mouseUp(button: PointerButton, modifiers: KeyModifiers)
    /// A complete click at the pointer's current location, with count for double/triple clicks.
    case click(button: PointerButton, count: Int, modifiers: KeyModifiers)
    /// Scrolls at the pointer's current location. `dx`/`dy` are touch deltas in points.
    case scroll(dx: Double, dy: Double, modifiers: KeyModifiers)
    /// macOS virtual key code (for example 36 = Return, 53 = Escape).
    case key(code: UInt16, modifiers: KeyModifiers)
    /// Literal text to type on the host, inserted as Unicode.
    case text(String)
}

/// macOS virtual key codes used by the on-screen keys. Raw values match Carbon's `kVK_*`.
public enum MacKey: UInt16, CaseIterable, Sendable {
    case returnKey = 36
    case tab = 48
    case space = 49
    case delete = 51
    case escape = 53
    case leftArrow = 123
    case rightArrow = 124
    case downArrow = 125
    case upArrow = 126
    case forwardDelete = 117
    case home = 115
    case end = 119
    case pageUp = 116
    case pageDown = 121
    case keyA = 0
    case keyC = 8
    case keyV = 9
    case keyZ = 6
    case keyX = 7
    case keyS = 1
    case keyW = 13
    case keyQ = 12
}

// MARK: - Wire messages

public struct VideoFrame: Equatable, Sendable {
    public var isKeyframe: Bool
    public var width: Int
    public var height: Int
    /// AVCC-style H.264: a sequence of big-endian UInt32 lengths followed by NAL units.
    public var data: Data

    public init(isKeyframe: Bool, width: Int, height: Int, data: Data) {
        self.isKeyframe = isKeyframe
        self.width = width
        self.height = height
        self.data = data
    }
}

public enum WireMessage: Equatable, Sendable {
    case video(VideoFrame)
    case control(ControlMessage)
    case input(InputEvent)
    case ping
    case pong

    private enum Kind: UInt8 {
        case video = 1
        case control = 2
        case input = 3
        case ping = 4
        case pong = 5
    }

    public func encoded() throws -> Data {
        var out = Data()
        switch self {
        case .video(let frame):
            guard frame.data.count + 10 <= HelmProtocol.maxFrameSize else {
                throw HelmProtocolError.frameTooLarge(frame.data.count + 10)
            }
            out.append(Kind.video.rawValue)
            out.append(frame.isKeyframe ? 1 : 0)
            out.appendUInt32(UInt32(clamping: frame.width))
            out.appendUInt32(UInt32(clamping: frame.height))
            out.append(frame.data)
        case .control(let message):
            out.append(Kind.control.rawValue)
            out.append(try JSONEncoder().encode(message))
        case .input(let event):
            out.append(Kind.input.rawValue)
            out.append(try JSONEncoder().encode(event))
        case .ping:
            out.append(Kind.ping.rawValue)
        case .pong:
            out.append(Kind.pong.rawValue)
        }
        return out
    }

    public init(decoding data: Data) throws {
        guard let first = data.first, let kind = Kind(rawValue: first) else {
            throw HelmProtocolError.invalidFrame("unknown message type")
        }
        let payload = data.dropFirst()
        switch kind {
        case .video:
            guard payload.count >= 9 else {
                throw HelmProtocolError.invalidFrame("short video header")
            }
            let bytes = Data(payload)
            let flags = bytes[bytes.startIndex]
            let width = Int(bytes.readUInt32(at: 1))
            let height = Int(bytes.readUInt32(at: 5))
            let body = bytes.subdata(in: 9..<bytes.count)
            self = .video(VideoFrame(isKeyframe: flags & 1 != 0, width: width, height: height, data: body))
        case .control:
            self = .control(try JSONDecoder().decode(ControlMessage.self, from: Data(payload)))
        case .input:
            self = .input(try JSONDecoder().decode(InputEvent.self, from: Data(payload)))
        case .ping:
            self = .ping
        case .pong:
            self = .pong
        }
    }
}

// MARK: - Data helpers

extension Data {
    public mutating func appendUInt32(_ value: UInt32) {
        var bigEndian = value.bigEndian
        Swift.withUnsafeBytes(of: &bigEndian) { append(contentsOf: $0) }
    }

    public mutating func appendUInt64(_ value: UInt64) {
        var bigEndian = value.bigEndian
        Swift.withUnsafeBytes(of: &bigEndian) { append(contentsOf: $0) }
    }

    public func readUInt32(at offset: Int) -> UInt32 {
        let start = startIndex + offset
        return (UInt32(self[start]) << 24)
            | (UInt32(self[start + 1]) << 16)
            | (UInt32(self[start + 2]) << 8)
            | UInt32(self[start + 3])
    }
}
