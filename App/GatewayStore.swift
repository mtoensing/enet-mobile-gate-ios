import SwiftUI
import ENetKit

@MainActor
final class GatewayStore: ObservableObject {
    @Published var host: String
    @Published var portText: String
    @Published var invertPosition: Bool { didSet { UserDefaults.standard.set(invertPosition, forKey: "invertPosition") } }
    @Published var channels: [Channel] = []
    @Published var states: [Int: ChannelState] = [:]
    @Published var connected = false
    @Published var busy = false
    @Published var searching = false
    @Published var progress = 0.0
    @Published var candidates: [GatewayCandidate] = []
    @Published var error: String?
    @Published var notice: String?
    @Published var lastUpdated: Date?
    @Published var projectID: String?
    @Published var hidden: Set<Int> = []
    @Published var showScenes: Bool { didSet { UserDefaults.standard.set(showScenes, forKey: "showScenes") } }
    let demo = ProcessInfo.processInfo.arguments.contains("--demo")
    private var activeHost: String?
    private var activePort: UInt16 = 9050
    private var discoveryTask: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        host = defaults.string(forKey: "gatewayHost") ?? ""
        portText = defaults.string(forKey: "gatewayPort") ?? "9050"
        invertPosition = defaults.object(forKey: "invertPosition") as? Bool ?? true
        showScenes = defaults.bool(forKey: "showScenes")
        if demo {
            channels = [Channel(id: 16, name: "Wohnzimmer", kind: "JALOUSIE"), Channel(id: 17, name: "Küche", kind: "JALOUSIE"), Channel(id: 18, name: "Steckdose", kind: "Binaer"), Channel(id: 19, name: "Stehlampe", kind: "Dimmer")]
            states = [16: ChannelState(number: 16, state: "ON", value: 30), 17: ChannelState(number: 17, state: "ON", value: 100), 18: ChannelState(number: 18, state: "OFF", value: 0), 19: ChannelState(number: 19, state: "ON", value: 65)]
            connected = true; projectID = "Demo"; lastUpdated = Date()
        }
    }

    var connectedAddress: String? { activeHost }

    var visibleChannels: [Channel] { channels.filter { !hidden.contains($0.id) && (showScenes || $0.kind.uppercased() != "SCENE") } }
    var canControl: Bool { connected && !busy && !searching && !demo }

    func connect() async {
        guard !busy && !searching && !demo else { return }
        let address = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty, let port = UInt16(portText), port > 0 else { error = "Bitte eine Gateway-Adresse und einen gültigen Port eingeben."; return }
        busy = true; error = nil; notice = nil; connected = false
        defer { busy = false }
        do {
            let client = GatewayClient(host: address, port: port)
            let project = try await client.project()
            if Task.isCancelled { return }
            activeHost = address; activePort = port; host = address
            channels = project.channels; projectID = project.id
            hidden = Set(UserDefaults.standard.array(forKey: "hidden.\(project.id)") as? [Int] ?? [])
            UserDefaults.standard.set(address, forKey: "gatewayHost")
            UserDefaults.standard.set(portText, forKey: "gatewayPort")
            states = [:]
            try await readStates(client)
        } catch is CancellationError { }
        catch { self.error = error.localizedDescription; states = [:] }
    }

    func refresh() async {
        guard !busy && !searching && !demo, let host = activeHost else { return }
        busy = true
        defer { busy = false }
        do { try await readStates(GatewayClient(host: host, port: activePort)); error = nil }
        catch is CancellationError { }
        catch { connected = false; self.error = error.localizedDescription }
    }

    private func readStates(_ client: GatewayClient) async throws {
        states = try await client.states(channels.filter { $0.kind.uppercased() != "SCENE" && !hidden.contains($0.id) }.map(\.id))
        connected = true; lastUpdated = Date()
    }

    func send(_ channel: Channel, state: String, value: Int? = nil) async {
        guard canControl, !hidden.contains(channel.id), let host = activeHost else { return }
        busy = true; error = nil; notice = nil
        defer { busy = false }
        let client = GatewayClient(host: host, port: activePort)
        do {
            try await client.set(channel.id, state: state, value: value)
            notice = "Befehl für \(channel.name) bestätigt."
            do { try await readStates(client) }
            catch { connected = false; self.error = "Befehl bestätigt, Zustand konnte nicht gelesen werden: \(error.localizedDescription)" }
        } catch {
            self.error = "\(error.localizedDescription) Der Befehl wurde nicht wiederholt."
        }
    }

    func setEnabled(_ channel: Channel, enabled: Bool) {
        if enabled { hidden.remove(channel.id) } else { hidden.insert(channel.id); states.removeValue(forKey: channel.id) }
        if let projectID { UserDefaults.standard.set(Array(hidden), forKey: "hidden.\(projectID)") }
    }

    func findGateways() {
        guard !searching && !busy && !demo else { return }
        searching = true; progress = 0; candidates = []; error = nil
        discoveryTask = Task { [self] in
            defer { searching = false; discoveryTask = nil }
            do {
                candidates = try await GatewayDiscovery.search { [weak self] done, total in
                    await self?.setProgress(Double(done) / Double(total))
                }
                if candidates.isEmpty && !Task.isCancelled { error = "Kein Mobile Gate gefunden. Prüfe WLAN und die Freigabe für „Lokales Netzwerk“, oder gib die IP-Adresse ein." }
            } catch is CancellationError { }
            catch { self.error = error.localizedDescription }
        }
    }

    private func setProgress(_ value: Double) { progress = value }
    func cancelSearch() { discoveryTask?.cancel() }

    func foregroundLoop() async {
        guard !demo else { return }
        if !host.isEmpty && activeHost == nil { await connect() }
        else { await refresh() }
        while !Task.isCancelled {
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
            await refresh()
        }
    }
}
