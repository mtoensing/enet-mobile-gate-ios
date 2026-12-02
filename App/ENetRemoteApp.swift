import SwiftUI
import ENetKit

@main
struct ENetRemoteApp: App {
    @StateObject private var store = GatewayStore()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RootView(store: store)
                .tint(.teal)
                .task(id: phase) {
                    if phase == .active { await store.foregroundLoop() }
                    else { store.cancelSearch() }
                }
        }
    }
}

private enum AppTab { case devices, settings }

struct RootView: View {
    @ObservedObject var store: GatewayStore
    @State private var selectedTab: AppTab
    init(store: GatewayStore) {
        self.store = store
        _selectedTab = State(initialValue: store.host.isEmpty && !store.demo ? .settings : .devices)
    }
    var body: some View {
        TabView(selection: $selectedTab) {
            DeviceListView(store: store, openSettings: { selectedTab = .settings })
                .tabItem { Label("Aktoren", systemImage: "square.grid.2x2") }.tag(AppTab.devices)
            GatewaySettingsView(store: store, onConnected: { selectedTab = .devices })
                .tabItem { Label("Einstellungen", systemImage: "slider.horizontal.3") }.tag(AppTab.settings)
        }
    }
}

struct DeviceListView: View {
    @ObservedObject var store: GatewayStore
    let openSettings: () -> Void
    @State private var newGroup = false
    @State private var editingGroup: ActorGroup?
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "network").font(.title2).foregroundStyle(.teal)
                        VStack(alignment: .leading, spacing: 4) {
                            Label(store.connected ? "Verbunden" : "Nicht verbunden", systemImage: store.connected ? "checkmark.circle.fill" : "wifi.slash")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(store.connected ? Color.primary : Color.secondary)
                            Text(store.demo ? "Demomodus · keine Geräteverbindung" : (store.connectedAddress ?? (store.host.isEmpty ? "Gateway in den Einstellungen verbinden" : store.host))).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if store.busy { ProgressView() }
                    }.padding(.vertical, 5)
                }
                if let error = store.error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red).font(.subheadline) } }
                if let notice = store.notice { Section { Label(notice, systemImage: "checkmark.circle").font(.subheadline) } }
                if !store.groups.isEmpty {
                    Section("Gruppen") {
                        ForEach(store.groups) { group in
                            GroupRow(store: store, group: group, edit: { editingGroup = group })
                                .padding(.vertical, 7)
                        }
                    }
                }
                if store.visibleChannels.isEmpty && store.groups.isEmpty {
                    ContentUnavailableView {
                        Label("Deine Aktoren", systemImage: "powerplug")
                    } description: {
                        Text(store.channels.isEmpty ? "Verbinde dein eNet Mobile Gate, um deine Geräte zu sehen." : "Blende die gewünschten Aktoren in den Einstellungen ein.")
                    } actions: { Button("Einstellungen öffnen", action: openSettings) }
                } else if !store.visibleChannels.isEmpty {
                    Section("Aktoren") {
                        ForEach(store.visibleChannels) { channel in
                            ChannelRow(store: store, channel: channel)
                                .padding(.vertical, 7)
                                .contextMenu {
                                    Button("Ausblenden", systemImage: "eye.slash") { store.setEnabled(channel, enabled: false) }
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button("Ausblenden", systemImage: "eye.slash") { store.setEnabled(channel, enabled: false) }.tint(.orange)
                                }
                        }
                    }
                }
                Section {
                    if let updated = store.lastUpdated {
                        HStack { Text("Letzte Abfrage"); Spacer(); Text(updated, style: .time) }.font(.caption).foregroundStyle(.secondary)
                    }
                    Text("Aktualisiert alle 15 Sekunden, solange die App geöffnet ist.").font(.caption).foregroundStyle(.secondary)
                    Text("eNet Remote \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0")").font(.caption2).foregroundStyle(.tertiary)
                }
            }
            .navigationTitle("eNet Remote")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Neue Gruppe", systemImage: "plus") { newGroup = true }
                        .disabled(store.channels.filter { ActorKind(rawValue: $0.kind.uppercased()) != nil }.count < 2)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { Task { await store.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(store.busy || store.searching || store.demo || store.channels.isEmpty)
                        .accessibilityLabel("Zustände aktualisieren")
                }
            }
            .refreshable { await store.refresh() }
            .sheet(isPresented: $newGroup) { GroupEditor(store: store) }
            .sheet(item: $editingGroup) { group in GroupEditor(store: store, existing: group) }
        }
    }
}

struct ChannelRow: View {
    @ObservedObject var store: GatewayStore
    let channel: Channel
    @State private var level = 50.0
    @State private var editing = false
    @State private var confirmScene = false
    var state: ChannelState? { store.states[channel.id] }
    var isCover: Bool { channel.kind.uppercased() == "JALOUSIE" }
    var displayedLevel: Int? { state?.level.map { isCover && store.invertPosition ? 100 - $0 : $0 } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: channel.symbol).foregroundStyle(.teal).frame(width: 26)
                Text(channel.name).font(.headline)
                Spacer()
                Text(status).font(.subheadline).foregroundStyle(.secondary)
            }
            switch channel.kind.uppercased() {
            case "JALOUSIE", "DIMMER":
                HStack {
                    Button(isCover ? "Öffnen" : "Ein") { perform(isCover ? "VALUE_BLINDS" : "ON", value: isCover ? (store.invertPosition ? 0 : 100) : nil) }
                    Button(isCover ? "Schließen" : "Aus") { perform(isCover ? "VALUE_BLINDS" : "OFF", value: isCover ? (store.invertPosition ? 100 : 0) : nil) }
                }.buttonStyle(.bordered).disabled(!store.canControl)
                HStack {
                    Slider(value: Binding(get: { level }, set: { level = $0; editing = true }), in: 0...100, step: 1)
                        .accessibilityLabel(isCover ? "Öffnung" : "Helligkeit")
                    Text("\(Int(level)) %").font(.subheadline.monospacedDigit()).frame(width: 50, alignment: .trailing)
                    Button("Setzen") {
                        let raw = isCover && store.invertPosition ? 100 - Int(level) : Int(level)
                        editing = false; perform(isCover ? "VALUE_BLINDS" : "VALUE_DIMM", value: raw)
                    }.buttonStyle(.bordered).disabled(!editing || !store.canControl)
                }.disabled(!store.canControl)
            case "BINAER":
                HStack {
                    Button("Ein") { perform("ON") }
                    Button("Aus") { perform("OFF") }
                }.buttonStyle(.bordered).disabled(!store.canControl)
            case "SCENE":
                Button("Szene aktivieren") { confirmScene = true }.buttonStyle(.bordered).disabled(!store.canControl)
                    .confirmationDialog("„\(channel.name)“ aktivieren?", isPresented: $confirmScene, titleVisibility: .visible) {
                        Button("Aktivieren") { perform("ON") }
                    } message: { Text("Eine Szene kann mehrere Aktoren gleichzeitig schalten.") }
            default: EmptyView()
            }
        }
        .onAppear { syncLevel() }
        .onChange(of: displayedLevel) { _, _ in if !editing { syncLevel() } }
    }
    private var status: String {
        guard store.connected else { return "Offline" }
        if channel.kind.uppercased() == "SCENE" { return "Szene" }
        if let value = displayedLevel, channel.kind.uppercased() != "BINAER" { return isCover ? "\(value) % offen" : "\(value) %" }
        if isCover { return state == nil ? "Keine Antwort" : "Unbekannt" }
        if let on = state?.isOn { return on ? "Ein" : "Aus" }
        return state == nil ? "Keine Antwort" : "Unbekannt"
    }
    private func syncLevel() { if let value = displayedLevel { level = Double(value) }; editing = false }
    private func perform(_ state: String, value: Int? = nil) { Task { await store.send(channel, state: state, value: value) } }
}

struct GatewaySettingsView: View {
    @ObservedObject var store: GatewayStore
    let onConnected: () -> Void
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Adresse") {
                        TextField("IP oder Hostname", text: $store.host).multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    }
                    LabeledContent("Port") { TextField("9050", text: $store.portText).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
                    Button {
                        Task { await store.connect(); if store.connected { onConnected() } }
                    } label: { HStack { Text("Verbinden"); Spacer(); if store.busy { ProgressView() } } }
                    .disabled(store.busy || store.searching || store.demo)
                } header: { Text("Mobile Gate") } footer: { Text("Direkte Verbindung im lokalen Netzwerk. Für das ältere Gira/Jung Mobile Gate, nicht den eNet Smart Home Server.") }
                Section {
                    if store.searching {
                        ProgressView(value: store.progress)
                        Button("Suche abbrechen", role: .cancel) { store.cancelSearch() }
                    } else { Button("Gateway im WLAN suchen", systemImage: "wifi") { store.findGateways() }.disabled(store.busy || store.demo) }
                    ForEach(store.candidates) { candidate in
                        Button {
                            store.host = candidate.host; store.portText = "9050"
                            Task { await store.connect(); if store.connected { onConnected() } }
                        } label: {
                            VStack(alignment: .leading) {
                                Text(candidate.host).font(.headline)
                                Text("Projekt \(candidate.projectID) · \(candidate.channels) Kanäle").font(.caption).foregroundStyle(.secondary)
                            }
                        }.disabled(store.busy)
                    }
                } header: { Text("Gateway finden") } footer: { Text("Sucht lesend im aktuellen WLAN-Subnetz (maximal 254 Adressen). Falls nichts gefunden wird, die Gateway-IP manuell eintragen.") }
                if let error = store.error { Section { Text(error).foregroundStyle(.red) } }
                Section {
                    Toggle("Rollladenposition umkehren", isOn: $store.invertPosition)
                    Toggle("Gateway-Szenen anzeigen", isOn: $store.showScenes)
                } footer: { Text("Standard: eNet 0 % entspricht vollständig offen. Szenen können auch Sammelfunktionen enthalten.") }
                if !store.channels.isEmpty {
                    Section {
                        ForEach(store.channels.filter { $0.kind.uppercased() != "SCENE" || store.showScenes }) { channel in
                            Toggle(isOn: Binding(get: { !store.hidden.contains(channel.id) }, set: { store.setEnabled(channel, enabled: $0) })) {
                                Label(channel.name, systemImage: channel.symbol)
                            }
                        }
                    } header: { Text("In der Einzelansicht anzeigen") } footer: { Text("Ausgeblendete Aktoren kannst du hier wieder einblenden. In ihren Gruppen bleiben sie bedienbar.") }
                }
                Section {
                    Text("Eine unabhängige App von [toensing.com](https://toensing.com). Kein Benutzerkonto, kein Cloud-Dienst.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Einstellungen")
        }
    }
}
