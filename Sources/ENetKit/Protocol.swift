import Foundation

public enum GatewayError: Error, LocalizedError, Sendable {
    case message(String)
    public var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

/// The gateway mixes numeric JSON values with numeric strings.
struct Scalar: Codable, Sendable {
    let value: String
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let text = try? c.decode(String.self) { value = text }
        else { value = String(try c.decode(Int.self)) }
    }
    func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(value) }
}

public struct Channel: Codable, Identifiable, Hashable, Sendable {
    public let id: Int
    public let name: String
    public let kind: String
    public var symbol: String {
        switch kind.uppercased() {
        case "BINAER": "powerplug.fill"
        case "DIMMER": "lightbulb.fill"
        case "JALOUSIE": "window.shade.closed"
        default: "sparkles"
        }
    }
    public init(id: Int, name: String, kind: String) { self.id = id; self.name = name; self.kind = kind }
    enum CodingKeys: String, CodingKey { case id = "NUMBER", name = "NAME", kind = "TYPE" }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let number = Int(try c.decode(Scalar.self, forKey: .id).value) else { throw GatewayError.message("Ungültige Kanalnummer.") }
        id = number
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Kanal \(number)"
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "NONE"
    }
}

public struct ChannelState: Codable, Sendable {
    public let number: Int
    public let state: String?
    public let value: Int?
    public var level: Int? { guard let value, (0...100).contains(value) else { return nil }; return value }
    public var isOn: Bool? {
        if state == "ON" { return true }
        if state == "OFF" { return false }
        return nil
    }
    public init(number: Int, state: String?, value: Int?) { self.number = number; self.state = state; self.value = value }
    enum CodingKeys: String, CodingKey { case number = "NUMBER", state = "STATE", value = "VALUE" }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let n = Int(try c.decode(Scalar.self, forKey: .number).value) else { throw GatewayError.message("Ungültige Kanalantwort.") }
        number = n; state = try c.decodeIfPresent(String.self, forKey: .state)
        value = try c.decodeIfPresent(Scalar.self, forKey: .value).flatMap { Int($0.value) }
    }
}

public struct Envelope: Decodable, Sendable {
    public let command: String
    public let items: [Channel]?
    public let values: [ChannelState]?
    private let project: Scalar?
    public var projectID: String? { project?.value }
    public let firmware: String?
    enum CodingKeys: String, CodingKey {
        case command = "CMD", items = "ITEMS", values = "VALUES", project = "PROJECT_ID", firmware = "FIRMWARE"
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        command = try c.decode(String.self, forKey: .command)
        // Subscription acknowledgements also use ITEMS, but contain integer IDs.
        items = command == "PROJECT_LIST_RES" ? try c.decodeIfPresent([Channel].self, forKey: .items) : nil
        values = ["ITEM_UPDATE_IND", "ITEM_VALUE_RES"].contains(command) ? try c.decodeIfPresent([ChannelState].self, forKey: .values) : nil
        project = try c.decodeIfPresent(Scalar.self, forKey: .project)
        firmware = try c.decodeIfPresent(String.self, forKey: .firmware)
    }
}

public struct Project: Sendable {
    public let id: String
    public let firmware: String?
    public let channels: [Channel]
}

/// TCP boundaries need not match JSON boundaries.
public struct FrameDecoder: Sendable {
    private var buffer = Data()
    public init() {}
    public mutating func append(_ data: Data) throws -> [Envelope] {
        buffer.append(data)
        guard buffer.count <= 1_048_576 else { throw GatewayError.message("Gateway-Antwort zu groß.") }
        let delimiter = Data([13, 10, 13, 10])
        var result: [Envelope] = []
        while let range = buffer.range(of: delimiter) {
            let frame = buffer.subdata(in: buffer.startIndex..<range.lowerBound)
            buffer.removeSubrange(buffer.startIndex..<range.upperBound)
            result.append(try JSONDecoder().decode(Envelope.self, from: frame))
        }
        return result
    }
}

public enum Wire {
    public static func request(_ command: String, fields: [String: any Sendable] = [:]) throws -> Data {
        var payload: [String: Any] = ["CMD": command, "PROTOCOL": "0.03", "TIMESTAMP": String(Int(Date().timeIntervalSince1970))]
        for (key, value) in fields { payload[key] = value }
        var data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        data.append(Data([13, 10, 13, 10])); return data
    }
    public static func set(channel: Int, state: String, value: Int? = nil) throws -> Data {
        guard ["ON", "OFF", "VALUE_DIMM", "VALUE_BLINDS"].contains(state), value.map({ (0...100).contains($0) }) ?? true else {
            throw GatewayError.message("Ungültiger Steuerbefehl.")
        }
        var item: [String: any Sendable] = ["NUMBER": channel, "STATE": state]
        if let value { item["VALUE"] = value }
        return try request("ITEM_VALUE_SET", fields: ["VALUES": [item]])
    }
}
