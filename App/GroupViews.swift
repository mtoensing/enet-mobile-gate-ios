import SwiftUI
import ENetKit

struct GroupEditor: View {
    @ObservedObject var store: GatewayStore
    let existing: ActorGroup?
    let close: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var kind: ActorKind
    @State private var selected: Set<Int>
    @State private var error: String?

    init(store: GatewayStore, existing: ActorGroup? = nil, close: (() -> Void)? = nil) {
        self.close = close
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
                        #if os(iOS)
                        .textInputAutocapitalization(.words)
                        #endif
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
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #else
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .top) {
                HStack {
                    Button("Abbrechen", action: finish)
                    Spacer()
                    Text(existing == nil ? "Neue Gruppe" : "Gruppe bearbeiten").font(.headline)
                    Spacer()
                    saveButton
                }
                .padding(12)
            }
            #endif
            #if os(iOS)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", action: finish) }
                ToolbarItem(placement: .confirmationAction) { saveButton }
            }
            #endif
        }
    }

    private func finish() {
        if let close { close() } else { dismiss() }
    }

    private var saveButton: some View {
        Button("Sichern") {
            do {
                let group = try ActorGroup(id: existing?.id ?? UUID(), name: name, kind: kind, memberIDs: selected)
                try store.saveGroup(group)
                finish()
            } catch { self.error = error.localizedDescription }
        }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selected.count < 2)
    }
}

struct GroupRow: View {
    @ObservedObject var store: GatewayStore
    let group: ActorGroup
    let edit: () -> Void
    @State private var confirmDelete = false
    @State private var positionReset = 0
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
                    PositionControl(currentLevel: uniformLevel,
                                    isCover: group.kind == .cover, canControl: store.canControl) { target in
                        await store.sendGroup(group, action: .level(target))
                    }
                    .id(positionReset)
                }
            } else { Button("Gruppe bearbeiten", action: edit) }
        }
        .contextMenu {
            Button("Gruppe bearbeiten", systemImage: "pencil", action: edit)
            Button("Gruppe löschen", systemImage: "trash", role: .destructive) { confirmDelete = true }
        }
        #if os(iOS)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Löschen", systemImage: "trash", role: .destructive) { confirmDelete = true }
            Button("Bearbeiten", systemImage: "pencil", action: edit).tint(Color("BrandAccent"))
        }
        #endif
        .confirmationDialog("Gruppe „\(group.name)“ löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Gruppe löschen", role: .destructive) { store.deleteGroup(group) }
        } message: { Text("Die zugehörigen Aktoren bleiben erhalten.") }
    }
    private func send(_ action: GroupAction) {
        positionReset += 1
        Task { await store.sendGroup(group, action: action) }
    }
}

/// A new target is an explicit choice, never a substitute for missing feedback.
struct PositionControl: View {
    let currentLevel: Int?
    let isCover: Bool
    let canControl: Bool
    let setPosition: (Int) async -> Bool

    private struct PendingTarget: Equatable {
        let id = UUID()
        let value: Int
    }

    @State private var manualTarget: Int?
    @State private var pendingTarget: PendingTarget?
    @State private var dragStart: Int?
    @State private var dragTarget: Int?

    private var displayedTarget: Int? { dragTarget ?? dragStart ?? pendingTarget?.value ?? currentLevel ?? manualTarget }

    var body: some View {
        if let target = displayedTarget {
            HStack {
                Slider(
                    value: Binding(
                        get: { Double(displayedTarget ?? target) },
                        set: { updateTarget(Int($0)) }
                    ),
                    in: 0...100,
                    step: 1,
                    onEditingChanged: editingChanged
                )
                .accessibilityLabel(isCover ? "Zielöffnung" : "Zielhelligkeit")
                Text("Ziel: \(target) %")
                    .font(.subheadline.monospacedDigit())
                    .fixedSize()
                    .frame(minWidth: 85, alignment: .trailing)
            }
            .disabled(!canControl)
            .onChange(of: currentLevel) { _, reportedLevel in
                if let pendingTarget, pendingTarget.value == reportedLevel {
                    self.pendingTarget = nil
                }
            }
            .task(id: pendingTarget) {
                guard let target = pendingTarget else { return }
                do { try await Task.sleep(for: .seconds(isCover ? 60 : 10)) }
                catch { return }
                if pendingTarget == target { pendingTarget = nil }
            }
        } else {
            Button(isCover ? "Zielposition wählen" : "Helligkeit wählen") {
                manualTarget = 50
            }.buttonStyle(.bordered).disabled(!canControl)
        }
    }

    private func updateTarget(_ target: Int) {
        if dragStart != nil {
            dragTarget = target
        } else if canControl, target != displayedTarget {
            // Accessibility and keyboard adjustments can change the slider without a drag.
            submit(target)
        }
    }

    private func editingChanged(_ editing: Bool) {
        if editing {
            dragStart = displayedTarget
            return
        }

        let start = dragStart
        let target = dragTarget
        dragStart = nil
        dragTarget = nil
        guard canControl, let start, let target, target != start else { return }
        submit(target)
    }

    private func submit(_ value: Int) {
        let target = PendingTarget(value: value)
        pendingTarget = target
        Task {
            let accepted = await setPosition(value)
            guard pendingTarget == target else { return }
            if !accepted { pendingTarget = nil }
        }
    }
}
