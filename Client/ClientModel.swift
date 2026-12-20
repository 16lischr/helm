import Combine
import CryptoKit
import Foundation
import HelmKit
import Network
import UIKit

struct PairingRequest: Identifiable {
    let id = UUID()
    var info: PairingInfo?
    var startWithScan: Bool
}

struct PairingDraft: Sendable {
    var host: String
    var port: Int
    var code: String
    var name: String
    /// Base64url host identity key, when pairing came from a QR code or link.
    var hostKey: String?

    init(host: String = "", port: Int = Int(HelmProtocol.defaultPort), code: String = "", name: String = "", hostKey: String? = nil) {
        self.host = host
        self.port = port
        self.code = code
        self.name = name
        self.hostKey = hostKey
    }

    init(info: PairingInfo) {
        self.host = info.host
        self.port = info.port
        self.code = info.code
        self.name = info.name
        self.hostKey = info.key
    }
}

enum PairingValidationError: LocalizedError {
    case emptyAddress
    case invalidPort
    case invalidCode
    case invalidHostKey

    var errorDescription: String? {
        switch self {
        case .emptyAddress: "Enter your Mac's IP address or hostname."
        case .invalidPort: "The port must be a number between 1 and 65535."
        case .invalidCode: "That pairing code doesn't look right. It has 12 letters and numbers, like K7QM-92XD-4FHT."
        case .invalidHostKey: "This pairing link was damaged. Scan the QR code again."
        }
    }
}

@MainActor
final class ClientModel: ObservableObject {
    @Published var hosts: [SavedHost] = []
    @Published var pairingRequest: PairingRequest?
    @Published var activeSession: SessionController?
    @Published var lastError: String?

    let identity: Curve25519.Signing.PrivateKey
    let deviceName: String

    init() {
        self.identity = ClientIdentity.loadOrCreate()
        self.deviceName = UIDevice.current.name

        let arguments = ProcessInfo.processInfo.arguments
        func argument(_ flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }

        if arguments.contains("-previewHosts") {
            let now = Date()
            self.hosts = [
                SavedHost(
                    name: "Christian's MacBook Pro",
                    address: "192.168.1.13",
                    port: 4356,
                    hostKey: "cHJldmlldy1ob3N0LWtleS0wMDAwMDAwMDAwMDA=",
                    pairedAt: now.addingTimeInterval(-86_400 * 11),
                    lastConnectedAt: now.addingTimeInterval(-3_600 * 2)
                ),
                SavedHost(
                    name: "Studio Mac mini",
                    address: "100.84.12.7",
                    port: 4356,
                    hostKey: "cHJldmlldy1ob3N0LWtleS0wMDAwMDAwMDAwMDE=",
                    pairedAt: now.addingTimeInterval(-86_400 * 30),
                    lastConnectedAt: now.addingTimeInterval(-86_400 * 2)
                )
            ]
        } else {
            self.hosts = SavedHostsStore.load()
        }

        // Screenshot helper: `-landscape` asks the active window scene to rotate
        // on iPad, where Helm supports every orientation.
        if arguments.contains("-landscape") {
            ClientAppDelegate.landscapeOnlyForScreenshots = true
            Task { @MainActor in
                for _ in 0..<5 {
                    try? await Task.sleep(for: .milliseconds(700))
                    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                    guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { continue }
                    do {
                        try await scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
                        NSLog("Helm: landscape geometry requested")
                        break
                    } catch {
                        NSLog("Helm: landscape request failed %@", "\(error)")
                    }
                }
            }
        }

        if let link = argument("-autoPair"), let info = PairingInfo(pairingLink: link) {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(650))
                guard let self else { return }
                do {
                    let host = try await self.pair(using: info)
                    self.connect(to: host)
                } catch {
                    self.lastError = self.pairingMessage(for: error)
                    print("[Helm] auto-pair failed: \(error)")
                }
            }
        } else if let name = argument("-autoConnect") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(650))
                guard let self else { return }
                if let host = self.hosts.first(where: { $0.name.localizedCaseInsensitiveContains(name) }) {
                    self.connect(to: host)
                }
            }
        }
    }

    // MARK: - Navigation and pairing

    func beginPairing(scan: Bool, prefill: PairingInfo? = nil) {
        pairingRequest = PairingRequest(info: prefill, startWithScan: scan && prefill == nil)
    }

    func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == HelmProtocol.urlScheme else { return }
        guard let info = PairingInfo(pairingLink: url.absoluteString) else {
            lastError = "That Helm link doesn't look like a pairing link."
            return
        }
        // If this Mac is already pinned, just update its address and connect.
        if let rawKey = info.key, let keyData = Base64URL.decode(rawKey) {
            let standardKey = keyData.base64EncodedString()
            if let index = hosts.firstIndex(where: { $0.hostKey == standardKey }) {
                hosts[index].address = info.host
                hosts[index].port = info.port
                SavedHostsStore.save(hosts)
                connect(to: hosts[index])
                return
            }
        }
        pairingRequest = PairingRequest(info: info, startWithScan: false)
    }

    func pair(using info: PairingInfo) async throws -> SavedHost {
        try await pair(using: PairingDraft(info: info))
    }

    func pair(using draft: PairingDraft) async throws -> SavedHost {
        let address = draft.host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty else { throw PairingValidationError.emptyAddress }
        guard (1...65535).contains(draft.port) else { throw PairingValidationError.invalidPort }
        guard let code = PairingCode.normalize(draft.code) else { throw PairingValidationError.invalidCode }

        var expectedHostId: String?
        if let hostKey = draft.hostKey {
            guard let keyData = Base64URL.decode(hostKey), keyData.count == 32 else {
                throw PairingValidationError.invalidHostKey
            }
            expectedHostId = keyData.base64EncodedString()
        }

        let transport = try await NWFrameTransport.connect(host: address, port: UInt16(draft.port), timeout: 8)
        let result = try await HelmHandshake.connect(
            transport: transport,
            mode: .pair,
            clientIdentity: identity,
            clientName: deviceName,
            pairingCode: code,
            expectedHostId: expectedHostId
        )
        await result.channel.close()

        let fallbackName = address
        var saved = SavedHost(
            name: result.hostName.isEmpty ? (draft.name.isEmpty ? fallbackName : draft.name) : result.hostName,
            address: address,
            port: draft.port,
            hostKey: result.hostId,
            pairedAt: Date(),
            lastConnectedAt: nil
        )
        if let index = hosts.firstIndex(where: { $0.hostKey == result.hostId }) {
            saved.id = hosts[index].id
            saved.pairedAt = hosts[index].pairedAt
            saved.lastConnectedAt = hosts[index].lastConnectedAt
            hosts[index] = saved
        } else {
            hosts.insert(saved, at: 0)
        }
        SavedHostsStore.save(hosts)
        return saved
    }

    // MARK: - Sessions

    func connect(to host: SavedHost, quality: VideoQuality = .balanced) {
        if let previous = activeSession {
            previous.disconnect()
        }
        let session = SessionController(host: host, identity: identity, deviceName: deviceName, quality: quality)
        if let index = hosts.firstIndex(where: { $0.id == host.id }) {
            hosts[index].lastConnectedAt = Date()
            SavedHostsStore.save(hosts)
        }
        activeSession = session
        session.start()
    }

    func closeSession(_ session: SessionController) {
        if activeSession?.id == session.id {
            session.disconnect()
            activeSession = nil
        }
        if let index = hosts.firstIndex(where: { $0.id == session.host.id }) {
            hosts[index].lastConnectedAt = Date()
            SavedHostsStore.save(hosts)
        }
    }

    func pairAgain(for session: SessionController) {
        let host = session.host
        let keyData = Data(base64Encoded: host.hostKey)
        let info = PairingInfo(
            host: host.address,
            port: host.port,
            key: keyData.map(Base64URL.encode),
            code: "",
            name: host.name
        )
        if activeSession?.id == session.id {
            session.disconnect()
            activeSession = nil
        }
        pairingRequest = PairingRequest(info: info, startWithScan: false)
    }

    func forget(_ host: SavedHost) {
        hosts.removeAll { $0.id == host.id }
        SavedHostsStore.save(hosts)
    }

    // MARK: - Friendly errors

    func pairingMessage(for error: Error) -> String {
        if let validation = error as? PairingValidationError {
            return validation.localizedDescription
        }
        if let protocolError = error as? HelmProtocolError {
            switch protocolError {
            case .remote("pairing_rejected"):
                return "That code wasn't accepted. Check the 12 characters shown on your Mac and try again."
            case .remote("pairing_closed"):
                return "Pairing is paused on that Mac. Flip “Allow new pairings” on and try again."
            case .hostKeyMismatch:
                return "The QR code and the Mac that answered don't match. Refresh the code on your Mac and scan again."
            case .timeout:
                return "The Mac didn't answer. Make sure Helm Host is open and you're on the same network."
            default:
                return protocolError.localizedDescription
            }
        }
        if let networkError = error as? NWError {
            switch networkError {
            case .posix(let code) where code == .ECONNREFUSED:
                return "Nothing answered at that address. Is Helm Host running and showing the same port?"
            case .posix(let code) where code == .EHOSTUNREACH || code == .ENETUNREACH:
                return "That address isn't reachable from this network."
            case .posix(let code) where code == .ETIMEDOUT:
                return "The Mac didn't answer in time."
            case .dns:
                return "That hostname couldn't be found."
            default:
                return networkError.localizedDescription
            }
        }
        return error.localizedDescription
    }
}
