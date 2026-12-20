import Foundation
import HelmKit
import Network

struct HostServerCallbacks: Sendable {
    var onListening: @Sendable (UInt16) -> Void
    var onError: @Sendable (String) -> Void
    var onSession: @Sendable (HostSession) -> Void
    var onSessionEvent: @Sendable (UUID, HostSessionEvent) -> Void
    var onHandshakeFailure: @Sendable (String) -> Void
}

/// Owns the TCP listener and turns accepted connections into authenticated
/// `HostSession`s. Ports 4356...4366 are tried in order if one is busy.
final class HostServer: @unchecked Sendable {
    struct Options: Sendable {
        var hostName: String
        var quality: VideoQuality
        var demoMode: Bool
    }

    private let queue = DispatchQueue(label: "studio.helm.server")
    private var listener: NWListener?
    private var auth: HostAuthConfiguration?
    private var callbacks: HostServerCallbacks?
    private var options: Options?
    private var generation = 0
    private var preferredPort: UInt16 = HelmProtocol.defaultPort
    private var port: UInt16 = HelmProtocol.defaultPort
    private var attempts = 0
    private var sessions: [UUID: HostSession] = [:]

    func start(
        preferredPort: UInt16,
        auth: HostAuthConfiguration,
        options: Options,
        callbacks: HostServerCallbacks
    ) {
        queue.async { [self] in
            stopLocked()
            generation += 1
            let currentGeneration = generation
            self.auth = auth
            self.options = options
            self.callbacks = callbacks
            self.preferredPort = preferredPort
            self.port = preferredPort
            self.attempts = 0
            openListener(generation: currentGeneration)
        }
    }

    func stop() {
        queue.async { [self] in stopLocked() }
    }

    func endSession(id: UUID) {
        queue.async { [self] in
            guard let session = sessions.removeValue(forKey: id) else { return }
            Task { await session.stopFromHost() }
        }
    }

    // MARK: - Listener

    private func openListener(generation: Int) {
        listener?.cancel()
        guard let portValue = NWEndpoint.Port(rawValue: port) else {
            callbacks?.onError("Invalid listening port \(port).")
            return
        }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        do {
            let listener = try NWListener(using: parameters, on: portValue)
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, self.generation == generation else { return }
                switch state {
                case .ready:
                    self.listener = listener
                    self.callbacks?.onListening(self.port)
                case .failed(let error):
                    listener?.cancel()
                    self.retryOrFail(after: error, generation: generation)
                case .waiting(let error):
                    listener?.cancel()
                    self.retryOrFail(after: error, generation: generation)
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection, generation: generation)
            }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            callbacks?.onError(error.localizedDescription)
        }
    }

    private func retryOrFail(after error: NWError, generation: Int) {
        guard generation == self.generation else { return }
        if attempts < 10, port < 65535 {
            attempts += 1
            port += 1
            openListener(generation: generation)
        } else {
            attempts = 0
            port = preferredPort
            callbacks?.onError("Helm couldn't open a port near \(preferredPort): \(error.localizedDescription)")
        }
    }

    // MARK: - Connections

    private func accept(_ connection: NWConnection, generation: Int) {
        guard generation == self.generation, let auth, let options, let callbacks else {
            connection.cancel()
            return
        }
        let transport = NWFrameTransport(connection: connection)
        Task.detached { [weak self] in
            do {
                try await transport.start(timeout: 8)
                let result = try await HelmHandshake.accept(transport: transport, configuration: auth)
                let session = HostSession(
                    channel: result.channel,
                    clientId: result.clientId,
                    clientName: result.clientName,
                    mode: result.mode,
                    hostName: options.hostName,
                    quality: options.quality,
                    demoMode: options.demoMode,
                    onEvent: { [weak self] id, event in
                        callbacks.onSessionEvent(id, event)
                        if case .ended = event {
                            self?.queue.async { [weak self] in
                                self?.sessions.removeValue(forKey: id)
                            }
                        }
                    }
                )
                let accepted: Bool = await withCheckedContinuation { continuation in
                    self?.queue.async { [weak self] in
                        guard let self, self.generation == generation else {
                            continuation.resume(returning: false)
                            return
                        }
                        guard self.sessions.count < 4 else {
                            continuation.resume(returning: false)
                            return
                        }
                        self.sessions[session.id] = session
                        continuation.resume(returning: true)
                    }
                }
                guard accepted else {
                    try? await result.channel.send(.control(.disconnect("This Mac already has four active Helm sessions.")))
                    await result.channel.close()
                    return
                }
                callbacks.onSession(session)
                await session.start()
            } catch {
                transport.close()
                callbacks.onHandshakeFailure(Self.describe(error))
            }
        }
    }

    private func stopLocked() {
        generation += 1
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
        let active = Array(sessions.values)
        sessions.removeAll()
        for session in active {
            Task { await session.stopFromHost() }
        }
    }

    private static func describe(_ error: Error) -> String {
        if case HelmProtocolError.remote(let reason) = error {
            switch reason {
            case "pairing_rejected": return "A device tried to pair with the wrong code."
            case "pairing_closed": return "A device tried to pair while pairing was paused."
            case "client_not_paired": return "An unpaired device tried to reconnect."
            default: return "A connection was refused: \(reason)."
            }
        }
        return error.localizedDescription
    }
}
