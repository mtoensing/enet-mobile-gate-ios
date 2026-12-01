import Foundation
import ENetKit

@main
struct Probe {
    static func main() async {
        do {
            let args = Array(CommandLine.arguments.dropFirst())
            guard let host = args.first else {
                print("Read-only use: swift run enet-probe <gateway-ip> [port]")
                return
            }
            if host == "--discover" {
                let gateways = try await GatewayDiscovery.search()
                for gateway in gateways { print("Gateway: \(gateway.host), project \(gateway.projectID), \(gateway.channels) channels") }
                print("Found: \(gateways.count)")
                return
            }
            let client = GatewayClient(host: host, port: args.count > 1 ? UInt16(args[1]) ?? 9050 : 9050)
            let project = try await client.project()
            let active = project.channels.filter { $0.kind.uppercased() != "SCENE" }
            let states = try await client.states(active.map(\.id))
            print("Project \(project.id): \(project.channels.count) channels, \(states.count) state responses")
            for channel in active {
                let state = states[channel.id]
                print("\(channel.id): \(channel.kind) – \(state?.state ?? "missing"), level \(state?.level.map(String.init) ?? "unknown")")
            }
        } catch { print("Gateway error: \(error.localizedDescription)"); exit(1) }
    }
}
