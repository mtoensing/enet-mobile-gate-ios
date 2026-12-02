import Testing
import Foundation
@testable import ENetKit

private func data(_ text: String) -> Data { Data(text.utf8) }

@Test func fragmentedAndCoalescedFrames() throws {
    var decoder = FrameDecoder()
    #expect(try decoder.append(data("{\"CMD\":\"PROJECT_")).isEmpty)
    let messages = try decoder.append(data("LIST_RES\",\"PROJECT_ID\":267,\"ITEMS\":[]}\r\n\r\n{\"CMD\":\"ITEM_UPDATE_IND\",\"VALUES\":[{\"NUMBER\":\"16\",\"VALUE\":\"-1\",\"STATE\":\"UNDEFINED\"}]}\r\n\r\n"))
    #expect(messages.count == 2)
    #expect(messages[0].projectID == "267")
    #expect(messages[1].values?.first?.level == nil)
    #expect(messages[1].values?.first?.isOn == nil)
}

@Test func commandsMatchOriginalProtocol() throws {
    let request = try Wire.set(channel: 16, state: "VALUE_BLINDS", value: 25)
    let json = try #require(JSONSerialization.jsonObject(with: request.dropLast(4)) as? [String: Any])
    #expect(json["CMD"] as? String == "ITEM_VALUE_SET")
    #expect(json["PROTOCOL"] as? String == "0.03")
    let values = try #require(json["VALUES"] as? [[String: Any]])
    #expect(values[0]["NUMBER"] as? Int == 16)
    #expect(values[0]["VALUE"] as? Int == 25)
    #expect(request.suffix(4) == Data([13,10,13,10]))
}

@Test func invalidControlIsRejected() {
    #expect(throws: (any Error).self) { try Wire.set(channel: 16, state: "STOP") }
    #expect(throws: (any Error).self) { try Wire.set(channel: 16, state: "VALUE_DIMM", value: 101) }
}

@Test func subnetSearchExcludesNetworkBroadcastAndOwnAddress() {
    let hosts = GatewayDiscovery.hosts(address: 0xc0a80142, mask: 0xffffff00)
    #expect(hosts.count == 253)
    #expect(hosts.contains("192.168.1.92"))
    #expect(!hosts.contains("192.168.1.66"))
    #expect(!hosts.contains("192.168.1.0"))
    #expect(!hosts.contains("192.168.1.255"))
    #expect(GatewayDiscovery.hosts(address: 0xc0a80142, mask: 0xffff0000).count == 253)
}

@Test func malformedFrameIsRejected() {
    var decoder = FrameDecoder()
    #expect(throws: (any Error).self) { try decoder.append(data("not-json\r\n\r\n")) }
}

@Test func channelTypesAndNumericStrings() throws {
    let channel = try JSONDecoder().decode(Channel.self, from: data("{\"NUMBER\":\"19\",\"NAME\":\"Küche\",\"TYPE\":\"Jalousie\"}"))
    #expect(channel.id == 19)
    #expect(channel.symbol == "window.shade.closed")
    let state = try JSONDecoder().decode(ChannelState.self, from: data("{\"NUMBER\":19,\"VALUE\":100,\"STATE\":\"ON\"}"))
    #expect(state.level == 100)
}

@Test func subscriptionAckContainsNumericItems() throws {
    var decoder = FrameDecoder()
    let messages = try decoder.append(data("{\"CMD\":\"ITEM_VALUE_SIGN_IN_RES\",\"ITEMS\":[16,17]}\r\n\r\n"))
    #expect(messages.first?.command == "ITEM_VALUE_SIGN_IN_RES")
    #expect(messages.first?.items == nil)
}

@Test func coverGroupUsesEveryMemberOnceAndMapsPosition() throws {
    let channels = [Channel(id: 16, name: "One", kind: "Jalousie"), Channel(id: 17, name: "Two", kind: "JALOUSIE")]
    let group = try ActorGroup(name: " Garten ", kind: .cover, memberIDs: [16, 17])
    let commands = try group.commands(for: .level(75), channels: channels, invertPosition: true)
    #expect(group.name == "Garten")
    #expect(commands.map(\.channel) == [16, 17])
    #expect(commands.allSatisfy { $0.state == "VALUE_BLINDS" && $0.value == 25 })
    #expect(try group.commands(for: .on, channels: channels, invertPosition: false).allSatisfy { $0.value == 100 })
}

@Test func invalidGroupSelectionFailsBeforeAnyCommands() throws {
    let group = try ActorGroup(name: "Group", kind: .cover, memberIDs: [16, 17])
    #expect(throws: (any Error).self) {
        try group.commands(for: .off, channels: [Channel(id: 16, name: "One", kind: "Jalousie")], invertPosition: true)
    }
    #expect(throws: (any Error).self) {
        try group.commands(for: .on, channels: [Channel(id: 16, name: "One", kind: "Jalousie"), Channel(id: 17, name: "Socket", kind: "Binaer")], invertPosition: true)
    }
    #expect(throws: (any Error).self) { try ActorGroup(name: " ", kind: .socket, memberIDs: [16, 17]) }
    #expect(throws: (any Error).self) { try ActorGroup(name: "One", kind: .socket, memberIDs: [16]) }
}

@Test func groupsPersistTheirIdentityAndSelection() throws {
    let group = try ActorGroup(name: "Lampen", kind: .light, memberIDs: [22, 24])
    let decoded = try JSONDecoder().decode(ActorGroup.self, from: JSONEncoder().encode(group))
    #expect(group == decoded)
    let channels = [Channel(id: 22, name: "One", kind: "DIMMER"), Channel(id: 24, name: "Two", kind: "Dimmer")]
    #expect(try decoded.commands(for: .level(60), channels: channels, invertPosition: true).allSatisfy { $0.state == "VALUE_DIMM" && $0.value == 60 })
}
