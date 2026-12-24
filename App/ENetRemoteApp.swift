import SwiftUI
import ENetKit

#if os(iOS)
@main
struct ENetRemoteApp: App {
    @StateObject private var store = GatewayStore()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RootView(store: store)
                .tint(Color("BrandAccent"))
                .task { await store.premium.monitor() }
                .task(id: store.premium.trialEnd) { await store.premium.expireTrial(at: store.premium.trialEnd) }
                .task(id: phase) {
                    if phase == .active { await store.premium.refresh() }
                }
                .task(id: phase) {
                    if phase == .active { await store.foregroundLoop() }
                    else { store.cancelSearch() }
                }
        }
    }
}

#endif

enum AppTab { case devices, settings }

#if os(iOS)

struct RootView: View {
    @ObservedObject var store: GatewayStore
    @State private var showPremium = false
    @State private var demoStore: GatewayStore?
    @State private var selectedTab: AppTab
    init(store: GatewayStore) {
        self.store = store
        _selectedTab = State(initialValue: store.host.isEmpty && !store.demo ? .settings : .devices)
    }
    var body: some View {
        TabView(selection: $selectedTab) {
            DeviceListView(store: store, openSettings: { selectedTab = .settings }, openPremium: { showPremium = true })
                .tabItem { Label("Aktoren", systemImage: "square.grid.2x2") }.tag(AppTab.devices)
            GatewaySettingsView(store: store, onConnected: { selectedTab = .devices }, openPremium: { showPremium = true }, openDemo: {
                demoStore = GatewayStore(demo: true, premium: store.premium)
            })
                .tabItem { Label("Einstellungen", systemImage: "slider.horizontal.3") }.tag(AppTab.settings)
        }
        .fullScreenCover(isPresented: showingDemo, content: demoContent)
        .sheet(isPresented: $showPremium) { PremiumView(premium: store.premium) }
    }

    private var showingDemo: Binding<Bool> {
        Binding(get: { demoStore != nil }, set: { if !$0 { demoStore = nil } })
    }

    @ViewBuilder
    private func demoContent() -> some View {
        if let demoStore {
            DemoView(store: demoStore, close: { self.demoStore = nil })
        }
    }

}

#endif

struct DeviceListView: View {
    @ObservedObject var store: GatewayStore
    let openSettings: () -> Void
    let openPremium: () -> Void
    var closeDemo: (() -> Void)? = nil
    @State private var newGroup = false
    @State private var editingGroup: ActorGroup?
    var body: some View {
        #if os(macOS)
        if newGroup || editingGroup != nil {
            GroupEditor(store: store, existing: editingGroup, close: closeEditor)
                .onChange(of: store.hasPremium) { _, hasPremium in
                    if !hasPremium { closeEditor() }
                }
        } else {
            deviceList
        }
        #else
        NavigationStack {
            deviceList
                .navigationTitle("eNet Remote")
                .toolbar {
                    if let closeDemo {
                        ToolbarItem(placement: .cancellationAction) { Button("Demo beenden", action: closeDemo) }
                    }
                    ToolbarItem(placement: .primaryAction) { newGroupButton }
                    ToolbarItem(placement: .primaryAction) { refreshButton }
                }
                .refreshable { await store.refresh() }
                .sheet(isPresented: $newGroup) { GroupEditor(store: store) }
                .sheet(item: $editingGroup) { group in GroupEditor(store: store, existing: group) }
                .onChange(of: store.hasPremium) { _, hasPremium in
                    if !hasPremium { closeEditor() }
                }
        }
        #endif
    }

    private func closeEditor() {
        newGroup = false
        editingGroup = nil
    }

    private var deviceList: some View {
        List {
            #if os(iOS)
            Section { GatewayStatusView(store: store) }
            #endif
            ActorGroupsSection(store: store, openPremium: openPremium, edit: { editingGroup = $0 })
            if store.visibleChannels.isEmpty && store.displayedGroups.isEmpty {
                ContentUnavailableView {
                    Label("Deine Aktoren", systemImage: "powerplug")
                } description: {
                    Text(store.channels.isEmpty ? "Verbinde dein eNet Mobile Gate, um deine Geräte zu sehen." : "Blende die gewünschten Aktoren in den Einstellungen ein.")
                } actions: { Button("Einstellungen öffnen", action: openSettings) }
            } else if !store.visibleChannels.isEmpty {
                #if os(macOS)
                let favorites = store.visibleChannels.filter { store.favoriteChannels.contains($0.id) }
                let remaining = store.visibleChannels.filter { !store.favoriteChannels.contains($0.id) }
                if !favorites.isEmpty { Section("Favoriten") { actorRows(favorites) } }
                if !remaining.isEmpty { Section("Aktoren") { actorRows(remaining) } }
                #else
                Section("Aktoren") { actorRows(store.visibleChannels) }
                #endif
            }
            Section {
                if let error = store.error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                        .font(.subheadline)
                }
                if let notice = store.notice {
                    Label(notice, systemImage: "checkmark.circle")
                        .font(.subheadline)
                }
                if let updated = store.lastUpdated {
                    HStack { Text("Letzte Abfrage"); Spacer(); Text(updated, style: .time) }.font(.caption).foregroundStyle(.secondary)
                }
                Text("Aktualisiert alle 15 Sekunden, solange die App geöffnet ist.").font(.caption).foregroundStyle(.secondary)
                Text("eNet Remote \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0")").font(.caption2).foregroundStyle(.tertiary)
            }
        }
        #if os(macOS)
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                GatewayStatusView(store: store)
                if let closeDemo {
                    Button("Demo beenden", action: closeDemo)
                } else {
                    newGroupButton
                    refreshButton
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
        #endif
    }

    private func actorRows(_ channels: [Channel]) -> some View {
        ForEach(channels) { channel in
            ChannelRow(store: store, channel: channel)
                .padding(.vertical, 7)
                .contextMenu {
                    Button("Ausblenden", systemImage: "eye.slash") { hide(channel) }
                    #if os(macOS)
                    if !store.demo {
                        let isFavorite = store.favoriteChannels.contains(channel.id)
                        Button(isFavorite ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen",
                               systemImage: isFavorite ? "star.slash" : "star") {
                            store.setFavorite(channel, enabled: !isFavorite)
                        }
                    }
                    #endif
                }
                #if os(iOS)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("Ausblenden", systemImage: "eye.slash") { hide(channel) }.tint(.orange)
                }
                #endif
        }
    }

    private var newGroupButton: some View {
        Button("Neue Gruppe", systemImage: store.hasPremium ? "plus" : "lock") {
            if store.hasPremium { newGroup = true } else { openPremium() }
        }
        .disabled(store.hasPremium && store.channels.filter { ActorKind(rawValue: $0.kind.uppercased()) != nil }.count < 2)
        .help("Neue Gruppe")
    }

    private var refreshButton: some View {
        Button { Task { await store.refresh() } } label: { Image(systemName: "arrow.clockwise") }
            .disabled(store.busy || store.searching || store.demo || store.channels.isEmpty)
            .accessibilityLabel("Zustände aktualisieren")
            .help("Zustände aktualisieren")
    }

    private func hide(_ channel: Channel) {
        if store.hasPremium { store.setEnabled(channel, enabled: false) }
        else { openPremium() }
    }
}

struct GatewayStatusView: View {
    @ObservedObject var store: GatewayStore

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "network").font(.title2).foregroundStyle(.tint)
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
}

struct ActorGroupsSection: View {
    @ObservedObject var store: GatewayStore
    let openPremium: () -> Void
    let edit: (ActorGroup) -> Void

    var body: some View {
        if !store.hasPremium || !store.groups.isEmpty {
            Section("Gruppen") {
                if store.hasPremium {
                    ForEach(store.groups) { group in
                        GroupRow(store: store, group: group, edit: { edit(group) })
                            .padding(.vertical, 7)
                    }
                } else if store.groups.isEmpty {
                    Button(action: openPremium) {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Aktoren gemeinsam steuern")
                                Text("Mit eNet Remote Pro")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "lock")
                        }
                    }
                } else {
                    ForEach(store.groups) { group in
                        Button(action: openPremium) {
                            Label(group.name, systemImage: "lock")
                        }
                        .accessibilityHint("Öffnet eNet Remote Pro")
                    }
                }
            }
        }
    }
}

#if os(iOS)
private struct DemoView: View {
    @ObservedObject var store: GatewayStore
    let close: () -> Void
    @State private var showPremium = false

    var body: some View {
        DeviceListView(store: store, openSettings: close, openPremium: { showPremium = true }, closeDemo: close)
            .sheet(isPresented: $showPremium) { PremiumView(premium: store.premium) }
    }
}

#endif

struct ChannelRow: View {
    @ObservedObject var store: GatewayStore
    let channel: Channel
    @State private var confirmScene = false
    @State private var positionReset = 0
    var state: ChannelState? { store.states[channel.id] }
    var isCover: Bool { channel.kind.uppercased() == "JALOUSIE" }
    var displayedLevel: Int? { state?.level.map { isCover && store.invertPosition ? 100 - $0 : $0 } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: channel.symbol).foregroundStyle(.tint).frame(width: 26)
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
                PositionControl(currentLevel: displayedLevel,
                                isCover: isCover, canControl: store.canControl) { target in
                    let raw = isCover && store.invertPosition ? 100 - target : target
                    return await store.send(channel, state: isCover ? "VALUE_BLINDS" : "VALUE_DIMM", value: raw)
                }
                .id(positionReset)
                if displayedLevel == nil {
                    Text("Das Gateway liefert derzeit keinen Positionswert.")
                        .font(.caption).foregroundStyle(.secondary)
                }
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
    }
    private var status: String {
        guard store.connected else { return "Offline" }
        if channel.kind.uppercased() == "SCENE" { return "Szene" }
        if let value = displayedLevel, channel.kind.uppercased() != "BINAER" { return isCover ? "\(value) % offen" : "\(value) %" }
        if isCover { return state == nil ? "Keine Antwort" : "Unbekannt" }
        if let on = state?.isOn { return on ? "Ein" : "Aus" }
        return state == nil ? "Keine Antwort" : "Unbekannt"
    }
    private func perform(_ state: String, value: Int? = nil) {
        positionReset += 1
        Task { await store.send(channel, state: state, value: value) }
    }
}

struct GatewaySettingsView: View {
    @ObservedObject var store: GatewayStore
    let onConnected: () -> Void
    let openPremium: () -> Void
    let openDemo: () -> Void
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Adresse") {
                        TextField("IP oder Hostname", text: $store.host).multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            #endif
                    }
                    LabeledContent("Port") {
                        TextField("9050", text: $store.portText).multilineTextAlignment(.trailing)
                        #if os(iOS)
                            .keyboardType(.numberPad)
                        #endif
                    }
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
                Section {
                    #if os(iOS)
                    Button("eNet Remote Pro", systemImage: "star", action: openPremium)
                    #endif
                    Button("Demo ohne Gateway", systemImage: "play.rectangle", action: openDemo)
                }
                #if os(macOS)
                MacPreferencesSection()
                #endif
                if !store.channels.isEmpty {
                    Section {
                        ForEach(store.channels.filter { $0.kind.uppercased() != "SCENE" || store.showScenes }) { channel in
                            Toggle(isOn: Binding(get: { !store.hiddenChannels.contains(channel.id) }, set: { enabled in
                                if store.hasPremium { store.setEnabled(channel, enabled: enabled) }
                                else { openPremium() }
                            })) {
                                Label(channel.name, systemImage: channel.symbol)
                            }
                        }
                    } header: { Text("In der Einzelansicht anzeigen") } footer: { Text("Mit Pro kannst du einzelne Aktoren ausblenden. In ihren Gruppen bleiben sie bedienbar.") }
                }
                Section {
                    Text("Eine unabhängige App von [toensing.com](https://toensing.com). Kein Benutzerkonto, kein Cloud-Dienst.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            #if os(macOS)
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            #endif
            .navigationTitle("Einstellungen")
        }
    }
}
