import Foundation
import Network

/// Every request has a bounded, short-lived connection. Control requests are never retried.
public struct GatewayClient: Sendable {
    public let host: String
    public let port: UInt16
    public init(host: String, port: UInt16 = 9050) { self.host = host; self.port = port }

    public func project(timeout: TimeInterval = 5) async throws -> Project {
        let response = try await exchange(try Wire.request("PROJECT_LIST_GET"), expected: "PROJECT_LIST_RES", timeout: timeout)
        guard let message = response.first, let id = message.projectID, !id.isEmpty, let items = message.items else {
            throw GatewayError.message("Kein gültiges eNet-Projekt empfangen.")
        }
        return Project(id: id, firmware: message.firmware, channels: items.filter { ["BINAER", "DIMMER", "JALOUSIE", "SCENE"].contains($0.kind.uppercased()) })
    }

    public func states(_ channels: [Int]) async throws -> [Int: ChannelState] {
        guard !channels.isEmpty else { return [:] }
        let response = try await exchange(try Wire.request("ITEM_VALUE_SIGN_IN_REQ", fields: ["ITEMS": channels]), expected: "ITEM_UPDATE_IND", channels: Set(channels))
        var result: [Int: ChannelState] = [:]
        for message in response { for state in message.values ?? [] where channels.contains(state.number) { result[state.number] = state } }
        return result
    }

    public func set(_ channel: Int, state: String, value: Int? = nil) async throws {
        let response = try await exchange(try Wire.set(channel: channel, state: state, value: value), expected: "ITEM_VALUE_RES")
        guard response.contains(where: { $0.values?.contains(where: { $0.number == channel }) == true }) else {
            throw GatewayError.message("Das Gateway hat den Kanal nicht bestätigt. Der Befehl wird nicht wiederholt.")
        }
    }

    private func exchange(_ request: Data, expected: String, channels: Set<Int> = [], timeout: TimeInterval = 5) async throws -> [Envelope] {
        let session = Exchange(host: host, port: port, request: request, expected: expected, channels: channels, timeout: timeout)
        return try await withTaskCancellationHandler {
            try await session.run()
        } onCancel: { session.cancel() }
    }
}

private final class Exchange: @unchecked Sendable {
    private let queue = DispatchQueue(label: "tv.marc.enet.exchange")
    private let connection: NWConnection
    private let request: Data
    private let expected: String
    private let channels: Set<Int>
    private let timeout: TimeInterval
    private var continuation: CheckedContinuation<[Envelope], any Error>?
    private var decoder = FrameDecoder()
    private var messages: [Envelope] = []
    private var received = Set<Int>()
    private var finished = false
    private var cancelled = false
    private var timer: DispatchWorkItem?

    init(host: String, port: UInt16, request: Data, expected: String, channels: Set<Int>, timeout: TimeInterval) {
        connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        self.request = request; self.expected = expected; self.channels = channels; self.timeout = timeout
    }

    func run() async throws -> [Envelope] {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                self.continuation = continuation
                if self.cancelled { self.finish(.failure(CancellationError())); return }
                let timer = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.finishPartialOrError(GatewayError.message("Das Gateway antwortet nicht rechtzeitig."))
                }
                self.timer = timer
                self.queue.asyncAfter(deadline: .now() + self.timeout, execute: timer)
                self.connection.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.connection.send(content: self.request, completion: .contentProcessed { [weak self] error in
                            guard let self else { return }
                            if let error { self.finish(.failure(error)) } else { self.receive() }
                        })
                    case .failed(let error): self.finishPartialOrError(error)
                    default: break
                    }
                }
                self.connection.start(queue: self.queue)
            }
        }
    }

    func cancel() {
        queue.async {
            self.cancelled = true
            if self.continuation != nil { self.finish(.failure(CancellationError())) }
        }
    }

    private func receive() {
        guard !finished else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, complete, error in
            guard let self, !self.finished else { return }
            do {
                if let data {
                    for message in try self.decoder.append(data) where message.command == self.expected {
                        self.messages.append(message)
                        self.received.formUnion((message.values ?? []).map(\.number))
                        if self.channels.isEmpty || self.channels.isSubset(of: self.received) {
                            self.finish(.success(self.messages)); return
                        }
                    }
                }
                if let error { self.finishPartialOrError(error) }
                else if complete { self.finishPartialOrError(GatewayError.message("Das Gateway hat die Verbindung beendet.")) }
                else { self.receive() }
            } catch { self.finish(.failure(GatewayError.message("Ungültige Gateway-Antwort: \(error.localizedDescription)"))) }
        }
    }

    private func finishPartialOrError(_ error: any Error) {
        if !channels.isEmpty && !received.intersection(channels).isEmpty { finish(.success(messages)) }
        else { finish(.failure(error)) }
    }

    private func finish(_ result: Result<[Envelope], any Error>) {
        guard !finished else { return }
        finished = true; timer?.cancel(); timer = nil
        connection.stateUpdateHandler = nil; connection.cancel()
        continuation?.resume(with: result); continuation = nil
    }
}
