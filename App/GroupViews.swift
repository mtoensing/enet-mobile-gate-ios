import SwiftUI
import ENetKit

struct GroupEditor: View {
    @ObservedObject var store: GatewayStore
    let existing: ActorGroup?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var kind: ActorKind
    @State private var selected: Set<Int>
    @State private var error: String?

    init(store: GatewayStore, existing: ActorGroup? = nil) {
        self.store = store; self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _kind = State(initialValue: existing?.kind ?? .cover)
        _selected = State(initialValue: existing?.memberIDs ?? [])
    }

    private var candidates: [Channel] { store.channels.filter { $0.kind.uppercased() == kind.rawValue } }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                        .textInputAutocapitalization(.words)
                    Picker("Gerätetyp", selection: $kind) {
                        ForEach(ActorKind.allCases) { kind in Text(kind.title).tag(kind) }
                    }
                    .onChange(of: kind) { _, _ in selected = [] }
                }
                Section {
                    ForEach(candidates) { channel in
                        Button {
                            if selected.contains(channel.id) { selected.remove(channel.id) }
                            else { selected.insert(channel.id) }
                        } label: {
                            HStack {
                                Label(channel.name, systemImage: channel.symbol).foregroundStyle(.primary)
                                Spacer()
                                if selected.contains(channel.id) { Image(systemName: "checkmark").fontWeight(.semibold) }
                            }
                        }
                        .accessibilityValue(selected.contains(channel.id) ? "Ausgewählt" : "Nicht ausgewählt")
                    }
                    if candidates.count < 2 { Text("Für eine Gruppe werden mindestens zwei Aktoren dieses Typs benötigt.").foregroundStyle(.secondary) }
                } header: { Text("Aktoren auswählen · \(selected.count)") }
                  footer: { Text("Eine Gruppe steuert auch ihre Aktoren, die du aus der Einzelansicht ausgeblendet hast.") }
                if let error { Section { Text(error).foregroundStyle(.red) } }
            }
            .navigationTitle(existing == nil ? "Neue Gruppe" : "Gruppe bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        do {
                            let group = try ActorGroup(id: existing?.id ?? UUID(), name: name, kind: kind, memberIDs: selected)
                            try store.saveGroup(group)
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selected.count < 2)
                }
            }
        }
    }
}

struct GroupRow: View {
    @ObservedObject var store: GatewayStore
    let group: ActorGroup
    let edit: () -> Void
    @State private var level = 0.0
    @State private var editing = false
    @State private var confirmDelete = false
    private var members: [Channel] { store.channels.filter { group.memberIDs.contains($0.id) } }
    private var validSelection: Bool {
        members.count == group.memberIDs.count && members.count >= 2 && members.allSatisfy { $0.kind.uppercased() == group.kind.rawValue }
    }
    private var levels: [Int] {
        members.compactMap { channel in
            store.states[channel.id]?.level.map { group.kind == .cover && store.invertPosition ? 100 - $0 : $0 }
        }
    }
    private var uniformLevel: Int? { levels.count == members.count && Set(levels).count == 1 ? levels.first : nil }
    private var status: String {
        guard validSelection else { return "Auswahl prüfen" }
        guard store.connected else { return "Offline" }
        if group.kind == .socket {
            let values = members.compactMap { store.states[$0.id]?.isOn }
            guard values.count == members.count else { return "Unbekannt" }
            return Set(values).count == 1 ? (values[0] ? "Ein" : "Aus") : "Gemischt"
        }
        if let value = uniformLevel { return group.kind == .cover ? "\(value) % offen" : "\(value) %" }
        return levels.count == members.count ? "Gemischt" : "Unbekannt"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: group.kind.symbol).foregroundStyle(.tint).frame(width: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text(group.name).font(.headline)
                    Text("\(members.count) Aktoren").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(status).font(.subheadline).foregroundStyle(.secondary)
            }
            if validSelection {
                HStack {
                    Button(group.kind == .cover ? "Alle öffnen" : "Alle ein") { send(.on) }
                    Button(group.kind == .cover ? "Alle schließen" : "Alle aus") { send(.off) }
                }.buttonStyle(.bordered).disabled(!store.canControl)
                if group.kind != .socket {
                    PositionControl(level: $level, editing: $editing, currentLevel: uniformLevel,
                                    isCover: group.kind == .cover, canControl: store.canControl) {
                        editing = false; send(.level(Int(level)))
                    }
                }
            } else { Button("Gruppe bearbeiten", action: edit) }
        }
        .onAppear { syncLevel() }
        .onChange(of: uniformLevel) { _, _ in if !editing { syncLevel() } }
        .contextMenu {
            Button("Gruppe bearbeiten", systemImage: "pencil", action: edit)
            Button("Gruppe löschen", systemImage: "trash", role: .destructive) { confirmDelete = true }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Löschen", systemImage: "trash", role: .destructive) { confirmDelete = true }
            Button("Bearbeiten", systemImage: "pencil", action: edit).tint(Color("BrandAccent"))
        }
        .confirmationDialog("Gruppe „\(group.name)“ löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Gruppe löschen", role: .destructive) { store.deleteGroup(group) }
        } message: { Text("Die zugehörigen Aktoren bleiben erhalten.") }
    }
    private func syncLevel() { if let value = uniformLevel { level = Double(value) }; editing = false }
    private func send(_ action: GroupAction) { Task { await store.sendGroup(group, action: action) } }
}

/// A new target is an explicit choice, never a substitute for missing feedback.
struct PositionControl: View {
    @Binding var level: Double
    @Binding var editing: Bool
    let currentLevel: Int?
    let isCover: Bool
    let canControl: Bool
    let setPosition: () -> Void

    var body: some View {
        if currentLevel != nil || editing {
            VStack(alignment: .leading, spacing: 4) {
                if editing { Text("Zielposition").font(.caption).foregroundStyle(.secondary) }
                HStack {
                    Slider(value: Binding(get: { editing ? level : Double(currentLevel ?? 0) }, set: { level = $0; editing = true }), in: 0...100, step: 1)
                        .accessibilityLabel(isCover ? "Zielöffnung" : "Zielhelligkeit")
                    Text("\(editing ? Int(level) : (currentLevel ?? 0)) %").font(.subheadline.monospacedDigit()).frame(width: 50, alignment: .trailing)
                    Button("Setzen", action: setPosition)
                        .buttonStyle(.bordered).disabled(!editing || !canControl)
                }
            }.disabled(!canControl)
        } else {
            Button(isCover ? "Zielposition wählen" : "Helligkeit wählen") {
                level = 50; editing = true
            }.buttonStyle(.bordered).disabled(!canControl)
        }
    }
}
