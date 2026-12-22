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
#if os(macOS)
    @Published private(set) var favoriteChannels: Set<Int> = []
#endif
    @Published private var hidden: Set<Int> = []
    @Published private(set) var groups: [ActorGroup] = []
    @Published var showScenes: Bool { didSet { UserDefaults.standard.set(showScenes, forKey: "showScenes") } }
    let demo: Bool
    let premium: PremiumStore
    private var activeHost: String?
    private var activePort: UInt16 = 9050
    private var discoveryTask: Task<Void, Never>?

    init(demo: Bool = ProcessInfo.processInfo.arguments.contains("--demo"), premium: PremiumStore = PremiumStore()) {
        self.demo = demo
        self.premium = premium
        let defaults = UserDefaults.standard
        host = defaults.string(forKey: "gatewayHost") ?? ""
        portText = defaults.string(forKey: "gatewayPort") ?? "9050"
        invertPosition = defaults.object(forKey: "invertPosition") as? Bool ?? true
        showScenes = defaults.bool(forKey: "showScenes")
        if demo {
            channels = [Channel(id: 16, name: "Wohnzimmer", kind: "JALOUSIE"), Channel(id: 17, name: "Küche", kind: "JALOUSIE"), Channel(id: 18, name: "Steckdose", kind: "Binaer"), Channel(id: 19, name: "Stehlampe", kind: "Dimmer")]
            states = [16: ChannelState(number: 16, state: "ON", value: 30), 17: ChannelState(number: 17, state: "ON", value: 100), 18: ChannelState(number: 18, state: "OFF", value: 0), 19: ChannelState(number: 19, state: "ON", value: 65)]
            connected = true; projectID = "Demo"; lastUpdated = Date()
            #if os(macOS)
            favoriteChannels = [16, 19]
            #endif
            groups = [(try? ActorGroup(name: "Alle Rollläden", kind: .cover, memberIDs: [16, 17]))].compactMap { $0 }
        }
    }

    var connectedAddress: String? { activeHost }
    private var groupStorageKey: String? {
        guard let activeHost, let projectID else { return nil }
        return "groups.\(activeHost):\(activePort).\(projectID)"
    }
    #if os(macOS)
    private var favoritesStorageKey: String? { groupStorageKey.map { "favorites.\($0)" } }

    func setFavorite(_ channel: Channel, enabled: Bool) {
        guard let key = favoritesStorageKey else { return }
        if enabled { favoriteChannels.insert(channel.id) }
        else { favoriteChannels.remove(channel.id) }
        UserDefaults.standard.set(favoriteChannels.sorted(), forKey: key)
    }
    #endif

    var hasPremium: Bool { premium.hasAccess }
    var displayedGroups: [ActorGroup] { hasPremium ? groups : [] }
    var hiddenChannels: Set<Int> { hasPremium ? hidden : [] }
    private var groupedIDs: Set<Int> { displayedGroups.reduce(into: Set<Int>()) { $0.formUnion($1.memberIDs) } }

    var visibleChannels: [Channel] { channels.filter { !hiddenChannels.contains($0.id) && (showScenes || $0.kind.uppercased() != "SCENE") } }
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
            #if os(macOS)
            favoriteChannels = Set(favoritesStorageKey.flatMap { UserDefaults.standard.array(forKey: $0) as? [Int] } ?? [])
            #endif
            groups = []
            if let key = groupStorageKey, let data = UserDefaults.standard.data(forKey: key) {
                do { groups = try JSONDecoder().decode([ActorGroup].self, from: data) }
                catch { notice = "Gespeicherte Gruppen konnten nicht gelesen werden." }
            }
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
        states = try await client.states(channels.filter { $0.kind.uppercased() != "SCENE" && (!hiddenChannels.contains($0.id) || groupedIDs.contains($0.id)) }.map(\.id))
        connected = true; lastUpdated = Date()
    }

    @discardableResult
    func send(_ channel: Channel, state: String, value: Int? = nil) async -> Bool {
        guard canControl, !hiddenChannels.contains(channel.id), let host = activeHost else { return false }
        busy = true; error = nil; notice = nil
        defer { busy = false }
        let client = GatewayClient(host: host, port: activePort)
        do {
            try await client.set(channel.id, state: state, value: value)
            notice = "Befehl für \(channel.name) bestätigt."
            do { try await readStates(client) }
            catch { connected = false; self.error = "Befehl bestätigt, Zustand konnte nicht gelesen werden: \(error.localizedDescription)" }
            return true
        } catch {
            self.error = "\(error.localizedDescription) Der Befehl wurde nicht wiederholt."
            return false
        }
    }

    func saveGroup(_ group: ActorGroup) throws {
        guard hasPremium else { throw GatewayError.message("Gruppen sind Teil von eNet Remote Pro.") }
        _ = try group.commands(for: .on, channels: channels, invertPosition: invertPosition)
        var updated = groups
        if let index = updated.firstIndex(where: { $0.id == group.id }) { updated[index] = group }
        else { updated.append(group) }
        try persistGroups(updated)
        groups = updated
    }

    func deleteGroup(_ group: ActorGroup) {
        guard hasPremium else { return }
        let updated = groups.filter { $0.id != group.id }
        do { try persistGroups(updated); groups = updated }
        catch { self.error = error.localizedDescription }
    }

    private func persistGroups(_ groups: [ActorGroup]) throws {
        if demo { return }
        guard let key = groupStorageKey else { throw GatewayError.message("Bitte zuerst ein Gateway verbinden.") }
        UserDefaults.standard.set(try JSONEncoder().encode(groups), forKey: key)
    }

    @discardableResult
    func sendGroup(_ group: ActorGroup, action: GroupAction) async -> Bool {
        guard hasPremium, canControl, let host = activeHost else { return false }
        let commands: [ActorCommand]
        do { commands = try group.commands(for: action, channels: channels, invertPosition: invertPosition) }
        catch { self.error = error.localizedDescription; return false }
        busy = true; error = nil; notice = nil
        defer { busy = false }
        let client = GatewayClient(host: host, port: activePort)
        var confirmed = 0
        var failed: [String] = []
        for command in commands {
            do { try await client.set(command.channel, state: command.state, value: command.value); confirmed += 1 }
            catch {
                failed.append(channels.first(where: { $0.id == command.channel })?.name ?? "Kanal \(command.channel)")
                // The in-flight command can have been accepted even if the response
                // was interrupted. Stop cancellation without repeating or undoing it.
                if Task.isCancelled { break }
            }
        }
        notice = "\(group.name): \(confirmed) von \(commands.count) Befehlen bestätigt."
        if !failed.isEmpty { error = "Keine Bestätigung: \(failed.joined(separator: ", ")). Befehle wurden nicht wiederholt." }
        do { try await readStates(client) }
        catch { connected = false; self.error = [self.error, "Zustände konnten nicht aktualisiert werden."].compactMap { $0 }.joined(separator: " ") }
        return confirmed == commands.count
    }

    func setEnabled(_ channel: Channel, enabled: Bool) {
        guard hasPremium else { return }
        if enabled { hidden.remove(channel.id) } else { hidden.insert(channel.id); if !groupedIDs.contains(channel.id) { states.removeValue(forKey: channel.id) } }
        if !demo, let projectID { UserDefaults.standard.set(Array(hidden), forKey: "hidden.\(projectID)") }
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
