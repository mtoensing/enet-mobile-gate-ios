import AppKit
import ENetKit
import ServiceManagement
import SwiftUI

@main
struct ENetRemoteMacApp: App {
    @StateObject private var store = GatewayStore()
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra = true
    @Environment(\.scenePhase) private var phase
    @State private var monitoring: Task<Void, Never>?

    var body: some Scene {
        Window("eNet Remote", id: "devices") {
            RootView(store: store)
                .frame(minWidth: 420, minHeight: 480)
                .tint(Color("BrandAccent"))
                .onAppear(perform: startMonitoring)
                .task(id: phase) {
                    if phase == .active { await store.foregroundLoop() }
                    else { store.cancelSearch() }
                }
                .task(id: store.premium.trialEnd) { await store.premium.expireTrial(at: store.premium.trialEnd) }
        }
        .defaultSize(width: 560, height: 660)

        Window("eNet Remote Pro", id: "pro") {
            MacProWindow(premium: store.premium)
                .tint(Color("BrandAccent"))
        }

        MenuBarExtra("eNet Remote", systemImage: "window.shade.closed", isInserted: $showMenuBarExtra) {
            QuickControls(store: store)
                .tint(Color("BrandAccent"))
                .onAppear(perform: startMonitoring)
                .task(id: store.premium.trialEnd) { await store.premium.expireTrial(at: store.premium.trialEnd) }
        }
        .menuBarExtraStyle(.window)
    }

    private func startMonitoring() {
        guard monitoring == nil else { return }
        monitoring = Task { await store.premium.monitor() }
    }
}

private struct QuickControls: View {
    @ObservedObject var store: GatewayStore
    @Environment(\.openWindow) private var openWindow

    private var favorites: [Channel] {
        store.visibleChannels.filter { store.favoriteChannels.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                GatewayStatusView(store: store)
                Button("Aktualisieren", systemImage: "arrow.clockwise") {
                    Task { await store.refresh() }
                }
                .labelStyle(.iconOnly)
                .disabled(store.busy || store.searching || store.connectedAddress == nil || store.demo)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            Divider()
            List {
                Section("Favoriten") {
                    ForEach(favorites) { channel in
                        ChannelRow(store: store, channel: channel)
                            .padding(.vertical, 5)
                    }
                    if favorites.isEmpty {
                        Button(store.connected ? "Favoriten auswählen …" : "Gateway einrichten …", action: openDashboard)
                    }
                }
                ActorGroupsSection(store: store, openPremium: openPro, edit: { _ in openDashboard() }, allowsManagement: false)
                if let error = store.error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }
            .listStyle(.inset)
            Divider()
            Button("eNet Remote öffnen …", action: openDashboard)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .frame(width: 380, height: 480)
        .task {
            await store.premium.refresh()
            await store.foregroundLoop()
        }
    }

    private func openPro() {
        openWindow(id: "pro")
        NSApp.activate()
    }

    private func openDashboard() {
        openWindow(id: "devices")
        NSApp.activate()
    }
}

private struct MacProWindow: View {
    let premium: PremiumStore
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        PremiumView(premium: premium, close: { dismissWindow(id: "pro") })
            .frame(minWidth: 440, minHeight: 420)
    }
}

struct MacPreferencesSection: View {
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra = true
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?

    var body: some View {
        Section("Mac") {
            Toggle("In Menüleiste anzeigen", isOn: $showMenuBarExtra)
            Toggle("Bei Anmeldung starten", isOn: Binding(
                get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                set: { enabled, _ in setLoginItem(enabled) }
            ))
            if loginStatus == .requiresApproval {
                Button("Anmeldeobjekte öffnen …") { SMAppService.openSystemSettingsLoginItems() }
            }
            if let loginError { Text(loginError).foregroundStyle(.red) }
        }
        .onAppear { loginStatus = SMAppService.mainApp.status }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginStatus = SMAppService.mainApp.status
        }
    }

    private func setLoginItem(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        loginStatus = SMAppService.mainApp.status
    }
}
