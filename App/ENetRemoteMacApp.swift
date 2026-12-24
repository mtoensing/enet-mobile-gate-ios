import AppKit
import ENetKit
import ServiceManagement
import SwiftUI

@main
struct ENetRemoteMacApp: App {
    @StateObject private var store = GatewayStore()
    var body: some Scene {
        MenuBarExtra("eNet Remote", systemImage: "window.shade.closed") {
            MenuPanel(store: store)
                .tint(Color("BrandAccent"))
                .task { await store.premium.monitor() }
                .task(id: store.premium.trialEnd) { await store.premium.expireTrial(at: store.premium.trialEnd) }
                .task { await store.foregroundLoop() }
                .onDisappear { store.cancelSearch() }
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuPanel: View {
    @ObservedObject var store: GatewayStore
    @State private var tab = AppTab.devices
    @State private var demoStore: GatewayStore?
    @State private var showPremium = false

    var body: some View {
        VStack(spacing: 0) {
            if showPremium {
                PremiumView(premium: store.premium, close: { showPremium = false })
            } else if let demoStore {
                DeviceListView(store: demoStore, openSettings: endDemo, openPremium: openPro, closeDemo: endDemo)
            } else {
                Picker("Ansicht", selection: $tab) {
                    Text("Aktoren").tag(AppTab.devices)
                    Text("Einstellungen").tag(AppTab.settings)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .padding(12)
                if tab == .devices {
                    DeviceListView(store: store, openSettings: { tab = .settings }, openPremium: openPro)
                } else {
                    GatewaySettingsView(store: store, onConnected: { tab = .devices }, openPremium: openPro,
                                        openDemo: { demoStore = GatewayStore(demo: true, premium: store.premium) })
                }
            }
            Divider()
            HStack {
                if !showPremium && demoStore == nil {
                    Button("eNet Remote Pro", systemImage: "star", action: openPro)
                }
                Spacer()
                Button("Beenden") { NSApp.terminate(nil) }
            }
            .padding(12)
        }
        .frame(width: 420, height: 560)
        .background { Color(nsColor: .windowBackgroundColor).ignoresSafeArea() }
    }

    private func openPro() { showPremium = true }
    private func endDemo() { demoStore = nil }
}

struct MacPreferencesSection: View {
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?

    var body: some View {
        Section("Mac") {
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
