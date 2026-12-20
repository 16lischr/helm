import CryptoKit
import Foundation
import HelmKit
import Darwin

struct PairedClient: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var pairedAt: Date
}

struct PersistedHostState: Codable, Sendable {
    var clients: [PairedClient] = []
    var pairingCode: String = PairingCode.generate()
    var quality: VideoQuality = .balanced
    var selectedAddress: String?
}

struct HostAddress: Identifiable, Hashable, Sendable {
    let interface: String
    let address: String

    var id: String { "\(interface)-\(address)" }

    var label: String {
        if address == "127.0.0.1" { return "This Mac · \(address)" }
        if address.hasPrefix("100.") { return "Tailscale · \(address)" }
        return "\(interface) · \(address)"
    }
}

enum HostStorage {
    static let directoryURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("HelmHost", isDirectory: true)
    }()

    private static var stateURL: URL { directoryURL.appendingPathComponent("state.json") }
    private static var identityURL: URL { directoryURL.appendingPathComponent("identity.key") }

    private static func ensureDirectory() {
        try? FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    static func loadState() -> PersistedHostState {
        guard let data = try? Data(contentsOf: stateURL),
              let state = try? JSONDecoder().decode(PersistedHostState.self, from: data) else {
            return PersistedHostState()
        }
        var fixed = state
        if PairingCode.normalize(fixed.pairingCode) == nil {
            fixed.pairingCode = PairingCode.generate()
        }
        return fixed
    }

    static func saveState(_ state: PersistedHostState) {
        ensureDirectory()
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: stateURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stateURL.path)
    }

    /// The host's long-term signing identity. Kept in Application Support with
    /// owner-only permissions so ad-hoc rebuilds don't trigger repeated Keychain prompts.
    static func loadOrCreateIdentity() -> Curve25519.Signing.PrivateKey {
        ensureDirectory()
        if let data = try? Data(contentsOf: identityURL),
           data.count == 32,
           let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) {
            return key
        }
        let key = Curve25519.Signing.PrivateKey()
        let data = key.rawRepresentation
        FileManager.default.createFile(atPath: identityURL.path, contents: data, attributes: [.posixPermissions: 0o600])
        return key
    }
}

/// Thread-safe security state shared between the UI and Network.framework callbacks.
final class HostVault: @unchecked Sendable {
    private let lock = NSLock()
    private var code: String
    private var pairingOpen = true
    private var clients: [String: String]

    init(code: String, clients: [PairedClient]) {
        self.code = code
        self.clients = Dictionary(uniqueKeysWithValues: clients.map { ($0.id, $0.name) })
    }

    func currentCode() -> String {
        lock.withLock { code }
    }

    func setCode(_ newCode: String) {
        lock.withLock { code = newCode }
    }

    func setPairingOpen(_ open: Bool) {
        lock.withLock { pairingOpen = open }
    }

    func isPairingOpen() -> Bool {
        lock.withLock { pairingOpen }
    }

    func isPaired(_ clientId: String) -> Bool {
        lock.withLock { clients[clientId] != nil }
    }

    func addClient(_ clientId: String, name: String) -> Bool {
        lock.withLock {
            let isNew = clients[clientId] == nil
            if isNew { clients[clientId] = name }
            return isNew
        }
    }

    func revoke(_ clientId: String) {
        _ = lock.withLock { clients.removeValue(forKey: clientId) }
    }

    func currentClientNames() -> [String] {
        lock.withLock { Array(clients.values) }
    }
}

enum NetworkInfo {
    /// Non-loopback IPv4 interfaces first (LAN, then Tailscale), loopback last.
    static func addresses() -> [HostAddress] {
        var results: [HostAddress] = []
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else {
            return [HostAddress(interface: "lo0", address: "127.0.0.1")]
        }
        defer { freeifaddrs(pointer) }
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let address = entry.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            let flags = Int32(entry.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let length = socklen_t(address.pointee.sa_len)
            guard getnameinfo(address, length, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let string = String(cString: host)
            guard !string.hasPrefix("169.254."), !string.hasPrefix("0.") else { continue }
            let name = String(cString: entry.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("utun") else { continue }
            if !results.contains(where: { $0.address == string }) {
                results.append(HostAddress(interface: name, address: string))
            }
        }
        results.sort { lhs, rhs in
            let lhsTailscale = lhs.address.hasPrefix("100.")
            let rhsTailscale = rhs.address.hasPrefix("100.")
            if lhsTailscale != rhsTailscale { return !lhsTailscale }
            if lhs.interface.hasPrefix("en") != rhs.interface.hasPrefix("en") { return lhs.interface.hasPrefix("en") }
            return lhs.interface < rhs.interface
        }
        results.append(HostAddress(interface: "lo0", address: "127.0.0.1"))
        return results
    }
}


func hostDebugLog(_ message: String) {
    NSLog("Helm Host: %@", message)
}
