import AppKit
import Combine
import CryptoKit
import Foundation
import HelmKit

@MainActor
final class HostModel: ObservableObject {
    @Published private(set) var clients: [PairedClient]
    @Published private(set) var pairingCode: String
    @Published var pairingOpen = true {
        didSet {
            guard pairingOpen != oldValue else { return }
            vault.setPairingOpen(pairingOpen)
        }
    }
    @Published private(set) var addresses: [HostAddress]
    @Published var selectedAddress: String {
        didSet {
            guard selectedAddress != oldValue else { return }
            persist()
        }
    }
    @Published var defaultQuality: VideoQuality {
        didSet {
            guard defaultQuality != oldValue else { return }
            persist()
        }
    }
    @Published private(set) var isListening = false
    @Published private(set) var port: UInt16
    @Published private(set) var sessions: [ActiveSessionSummary] = []
    @Published private(set) var screenPermissionGranted = false
    @Published private(set) var accessibilityGranted = false
    @Published var lastNotice: String?
    @Published var lastError: String?

    let hostName: String
    let identity: Curve25519.Signing.PrivateKey
    let isDemo: Bool

    private let vault: HostVault
    private let basePort: UInt16
    /// The pairing code saved to disk. A `-pairCode` launch override is used
    /// for this run only so demo/testing codes never replace the real one.
    private var persistedPairingCode: String
    private var server: HostServer?
    private var hasStarted = false
    private var cancellables = Set<AnyCancellable>()

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        func argument(_ flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }

        let demo = arguments.contains("-demo")
        let state = HostStorage.loadState()
        let identity = HostStorage.loadOrCreateIdentity()
        let name = argument("-hostName")
            ?? Host.current().localizedName
            ?? ProcessInfo.processInfo.hostName.replacingOccurrences(of: ".local", with: "")
        let storedCode = PairingCode.normalize(state.pairingCode) ?? PairingCode.generate()
        let normalizedCode = argument("-pairCode").flatMap(PairingCode.normalize) ?? storedCode
        let available = NetworkInfo.addresses()
        let requestedAddress = argument("-address")
        let initialAddress: String = {
            if let requestedAddress, available.contains(where: { $0.address == requestedAddress }) { return requestedAddress }
            if let saved = state.selectedAddress, available.contains(where: { $0.address == saved }) { return saved }
            return available.first?.address ?? "127.0.0.1"
        }()
        let requestedPort = argument("-port").flatMap(UInt16.init) ?? HelmProtocol.defaultPort

        self.isDemo = demo
        self.hostName = name
        self.identity = identity
        self.vault = HostVault(code: normalizedCode, clients: state.clients)
        self.clients = state.clients
        self.pairingCode = normalizedCode
        self.addresses = available
        self.selectedAddress = initialAddress
        self.defaultQuality = state.quality
        self.basePort = requestedPort
        self.port = requestedPort
        self.persistedPairingCode = storedCode

        refreshPermissions()
        persist()

        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshPermissions() }
            }
            .store(in: &cancellables)
    }

    // MARK: - Derived pairing info

    var formattedPairingCode: String {
        PairingCode.formatted(pairingCode)
    }

    var pairingInfo: PairingInfo {
        PairingInfo(
            host: selectedAddress,
            port: Int(port),
            key: Base64URL.encode(identity.publicKey.rawRepresentation),
            code: pairingCode,
            name: hostName
        )
    }

    var pairingLink: String {
        pairingInfo.pairingLink
    }

    var canPair: Bool {
        isListening && pairingOpen
    }

    var selectedAddressLabel: String {
        addresses.first(where: { $0.address == selectedAddress })?.interface.uppercased() ?? "LOCAL"
    }

    // MARK: - Lifecycle

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        let auth = HostAuthConfiguration(
            hostIdentity: identity,
            hostName: hostName,
            pairingCode: { [vault] in vault.currentCode() },
            pairingOpen: { [vault] in vault.isPairingOpen() },
            isClientPaired: { [vault] clientId in vault.isPaired(clientId) },
            registerClient: { [weak self, vault] clientId, name in
                let added = vault.addClient(clientId, name: name)
                Task { @MainActor [weak self] in
                    self?.clientDidPair(clientId: clientId, name: name, isNew: added)
                }
            }
        )
        let callbacks = HostServerCallbacks(
            onListening: { [weak self] port in
                Task { @MainActor [weak self] in self?.didStartListening(port: port) }
            },
            onError: { [weak self] message in
                Task { @MainActor [weak self] in
                    self?.lastError = message
                    self?.isListening = false
                }
            },
            onSession: { [weak self] session in
                Task { @MainActor [weak self] in self?.addSession(session) }
            },
            onSessionEvent: { [weak self] id, event in
                Task { @MainActor [weak self] in self?.handle(event: event, sessionID: id) }
            },
            onHandshakeFailure: { [weak self] message in
                Task { @MainActor [weak self] in self?.lastNotice = message }
            }
        )
        let server = HostServer()
        self.server = server
        server.start(
            preferredPort: basePort,
            auth: auth,
            options: HostServer.Options(hostName: hostName, quality: defaultQuality, demoMode: isDemo),
            callbacks: callbacks
        )
    }

    func stop() {
        server?.stop()
        server = nil
        hasStarted = false
        isListening = false
        sessions.removeAll()
    }

    // MARK: - Pairing and clients

    func regenerateCode() {
        let code = PairingCode.generate()
        pairingCode = code
        persistedPairingCode = code
        vault.setCode(code)
        persist()
        lastNotice = "New pairing code ready. Already-paired devices stay connected."
    }

    func copyPairingLink() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(pairingLink, forType: .string)
        lastNotice = "Pairing link copied to the clipboard."
    }

    func revoke(_ client: PairedClient) {
        vault.revoke(client.id)
        clients.removeAll { $0.id == client.id }
        persist()
        for session in sessions where session.clientId == client.id {
            server?.endSession(id: session.id)
        }
        lastNotice = "\(client.name) was revoked."
    }

    func endSession(id: UUID) {
        if let server {
            server.endSession(id: id)
        } else {
            sessions.removeAll { $0.id == id }
        }
    }

    private func clientDidPair(clientId: String, name: String, isNew: Bool) {
        if isNew || !clients.contains(where: { $0.id == clientId }) {
            clients.removeAll { $0.id == clientId }
            clients.append(PairedClient(id: clientId, name: name.isEmpty ? "Unnamed device" : name, pairedAt: Date()))
            clients.sort { $0.pairedAt > $1.pairedAt }
            persist()
            lastNotice = "\(name.isEmpty ? "A new device" : name) paired with this Mac."
        }
    }

    private func persist() {
        HostStorage.saveState(
            PersistedHostState(
                clients: clients,
                pairingCode: persistedPairingCode,
                quality: defaultQuality,
                selectedAddress: selectedAddress
            )
        )
    }

    // MARK: - Sessions

    private func didStartListening(port: UInt16) {
        self.port = port
        self.isListening = true
        self.lastError = nil
    }

    private func addSession(_ session: HostSession) {
        guard !sessions.contains(where: { $0.id == session.id }) else { return }
        sessions.insert(session.initialSummary, at: 0)
        lastNotice = "\(session.clientName) connected."
    }

    private func handle(event: HostSessionEvent, sessionID: UUID) {
        guard let index = sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        switch event {
        case .info(let info):
            sessions[index].displayName = info.displayName
            sessions[index].pixelWidth = info.pixelWidth
            sessions[index].pixelHeight = info.pixelHeight
        case .stats(let stats):
            sessions[index].stats = stats
        case .quality(let quality):
            sessions[index].quality = quality
        case .activity(let label):
            sessions[index].lastActivity = label
        case .ended(let reason):
            let clientName = sessions[index].clientName
            sessions.remove(at: index)
            if reason != "Client disconnected." {
                lastNotice = "\(clientName): \(reason)"
            }
        }
    }

    // MARK: - Permissions

    func refreshPermissions() {
        screenPermissionGranted = CGPreflightScreenCaptureAccess()
        accessibilityGranted = CGPreflightPostEventAccess()
        refreshAddresses()
    }

    private func refreshAddresses() {
        let updated = NetworkInfo.addresses()
        guard updated != addresses else { return }
        addresses = updated
        if !updated.contains(where: { $0.address == selectedAddress }) {
            selectedAddress = updated.first?.address ?? "127.0.0.1"
        }
    }

    func requestScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
        openPrivacyPane("Privacy_ScreenCapture")
        lastNotice = "Allow Helm Host in Screen Recording, then come back to this window."
        schedulePermissionRefresh()
    }

    func requestAccessibility() {
        _ = CGRequestPostEventAccess()
        openPrivacyPane("Privacy_Accessibility")
        lastNotice = "Switch Helm Host on under Accessibility. Input works as soon as it's enabled."
        schedulePermissionRefresh()
    }

    private func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    private func schedulePermissionRefresh() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            self?.refreshPermissions()
        }
    }
}
