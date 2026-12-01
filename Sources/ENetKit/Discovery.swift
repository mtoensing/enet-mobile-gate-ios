import Foundation
import Darwin

public struct GatewayCandidate: Identifiable, Hashable, Sendable {
    public var id: String { host }
    public let host: String
    public let projectID: String
    public let channels: Int
}

public enum GatewayDiscovery {
    /// A read-only TCP project request positively identifies the old Mobile Gate.
    /// No multicast entitlement or speculative control commands are needed.
    public static func search(hosts: [String]? = nil, progress: @escaping @Sendable (Int, Int) async -> Void = { _, _ in }) async throws -> [GatewayCandidate] {
        let hosts = try hosts ?? localHosts()
        guard !hosts.isEmpty else { throw GatewayError.message("Kein WLAN-Netz gefunden. Bitte die IP-Adresse manuell eingeben.") }
        return await withTaskGroup(of: GatewayCandidate?.self) { group in
            var next = 0
            var done = 0
            var result: [GatewayCandidate] = []
            func enqueue(_ host: String) {
                group.addTask {
                    guard !Task.isCancelled else { return nil }
                    guard let project = try? await GatewayClient(host: host).project(timeout: 0.9) else { return nil }
                    return GatewayCandidate(host: host, projectID: project.id, channels: project.channels.count)
                }
            }
            while next < min(12, hosts.count) { enqueue(hosts[next]); next += 1 }
            for await candidate in group {
                done += 1
                if let candidate { result.append(candidate) }
                await progress(done, hosts.count)
                if Task.isCancelled { group.cancelAll(); break }
                if next < hosts.count { enqueue(hosts[next]); next += 1 }
            }
            return result.sorted { $0.host.localizedStandardCompare($1.host) == .orderedAscending }
        }
    }

    public static func localHosts() throws -> [String] {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0 else { throw GatewayError.message("Das lokale Netzwerk konnte nicht gelesen werden.") }
        defer { freeifaddrs(addresses) }
        var current = addresses
        while let item = current {
            defer { current = item.pointee.ifa_next }
            guard let address = item.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  String(cString: item.pointee.ifa_name) == "en0", let maskAddress = item.pointee.ifa_netmask else { continue }
            let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            let mask = maskAddress.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            return hosts(address: ip, mask: mask)
        }
        return []
    }

    /// Large LANs are deliberately limited to the current /24, not scanned in full.
    public static func hosts(address: UInt32, mask: UInt32) -> [String] {
        let mask = (mask.nonzeroBitCount < 24) ? UInt32(0xffffff00) : mask
        let network = address & mask
        let broadcast = network | ~mask
        guard broadcast > network + 1 else { return [] }
        return ((network + 1)..<broadcast).filter { $0 != address }.map {
            "\(($0 >> 24) & 255).\(($0 >> 16) & 255).\(($0 >> 8) & 255).\($0 & 255)"
        }
    }
}
