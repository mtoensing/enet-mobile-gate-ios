import Foundation

public enum ActorKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case cover = "JALOUSIE", light = "DIMMER", socket = "BINAER"
    public var id: String { rawValue }
    public var title: String {
        switch self { case .cover: "Rollläden"; case .light: "Lichter"; case .socket: "Steckdosen" }
    }
    public var symbol: String {
        switch self { case .cover: "window.shade.closed"; case .light: "lightbulb.fill"; case .socket: "powerplug.fill" }
    }
}

public enum GroupAction: Sendable { case on, off, level(Int) }

public struct ActorCommand: Equatable, Sendable {
    public let channel: Int
    public let state: String
    public let value: Int?
}

public struct ActorGroup: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let kind: ActorKind
    public let memberIDs: Set<Int>

    public init(id: UUID = UUID(), name: String, kind: ActorKind, memberIDs: Set<Int>) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw GatewayError.message("Bitte einen Gruppennamen eingeben.") }
        guard memberIDs.count >= 2 else { throw GatewayError.message("Wähle mindestens zwei Aktoren aus.") }
        self.id = id; self.name = name; self.kind = kind; self.memberIDs = memberIDs
    }

    /// Validate the complete selection before dispatching any physical command.
    public func commands(for action: GroupAction, channels: [Channel], invertPosition: Bool) throws -> [ActorCommand] {
        let members = channels.filter { memberIDs.contains($0.id) }
        guard memberIDs.count >= 2, members.count == memberIDs.count,
              members.allSatisfy({ $0.kind.uppercased() == kind.rawValue }) else {
            throw GatewayError.message("Die Aktorenauswahl dieser Gruppe hat sich geändert. Bitte die Gruppe bearbeiten.")
        }
        let state: String
        let value: Int?
        switch (kind, action) {
        case (.cover, .on): state = "VALUE_BLINDS"; value = invertPosition ? 0 : 100
        case (.cover, .off): state = "VALUE_BLINDS"; value = invertPosition ? 100 : 0
        case (.cover, .level(let level)):
            guard (0...100).contains(level) else { throw GatewayError.message("Position außerhalb von 0 bis 100 %.") }
            state = "VALUE_BLINDS"; value = invertPosition ? 100 - level : level
        case (.light, .level(let level)):
            guard (0...100).contains(level) else { throw GatewayError.message("Helligkeit außerhalb von 0 bis 100 %.") }
            state = "VALUE_DIMM"; value = level
        case (.socket, .level): throw GatewayError.message("Diese Gruppe unterstützt nur Ein und Aus.")
        case (_, .on): state = "ON"; value = nil
        case (_, .off): state = "OFF"; value = nil
        }
        return members.sorted { $0.id < $1.id }.map { ActorCommand(channel: $0.id, state: state, value: value) }
    }
}
