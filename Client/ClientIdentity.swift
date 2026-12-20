import CryptoKit
import Foundation
import HelmKit
import Security

struct SavedHost: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var name: String
    var address: String
    var port: Int
    var hostKey: String
    var pairedAt: Date = Date()
    var lastConnectedAt: Date?

    var endpoint: String {
        "\(address):\(port)"
    }
}

enum SavedHostsStore {
    private static let key = "studio.helm.savedHosts.v1"

    static func load() -> [SavedHost] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let hosts = try? JSONDecoder().decode([SavedHost].self, from: data) else {
            return []
        }
        return hosts
    }

    static func save(_ hosts: [SavedHost]) {
        guard let data = try? JSONEncoder().encode(hosts) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

/// Loads (or creates once) the device's Ed25519 signing identity. The private
/// key never leaves the Keychain; the Mac pins its public half when pairing.
enum ClientIdentity {
    private static let service = "studio.helm.client"
    private static let account = "device-signing-key"

    static func loadOrCreate() -> Curve25519.Signing.PrivateKey {
        if let data = read(),
           data.count == 32,
           let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) {
            return key
        }
        let key = Curve25519.Signing.PrivateKey()
        save(key.rawRepresentation)
        return key
    }

    private static func read() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    private static func save(_ data: Data) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }
}
