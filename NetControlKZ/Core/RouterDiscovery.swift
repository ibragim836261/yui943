import Foundation

struct LocalInterface: Equatable {
    let name: String
    let address: String
    let netmask: String
}

struct DiscoveredRouter: Identifiable, Equatable {
    let host: String
    let useHTTPS: Bool
    let fingerprint: RouterFingerprint?
    var id: String { (useHTTPS ? "https://" : "http://") + host }
}

/// Finds the router on the current Wi-Fi network. iOS has no public API for the default
/// gateway, so candidates come from the phone's own subnet (.1 / .254) plus well-known
/// factory addresses; each one is probed with an unauthenticated request.
enum RouterDiscovery {
    static let commonGateways = [
        "192.168.0.1", "192.168.1.1", "192.168.1.254", "192.168.100.1", "192.168.8.1",
        "192.168.88.1", "192.168.31.1", "192.168.2.1", "192.168.10.1", "192.168.50.1",
        "10.0.0.1", "10.0.1.1", "192.168.123.254"
    ]

    static func ipv4ToInt(_ text: String) -> UInt32? {
        let parts = text.split(separator: ".")
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for part in parts {
            guard let octet = UInt8(part) else { return nil }
            value = (value << 8) | UInt32(octet)
        }
        return value
    }

    static func intToIPv4(_ value: UInt32) -> String {
        let first = (value >> 24) & 0xFF
        let second = (value >> 16) & 0xFF
        let third = (value >> 8) & 0xFF
        let fourth = value & 0xFF
        return "\(first).\(second).\(third).\(fourth)"
    }

    /// Pure function: candidate router addresses for the given local interfaces.
    static func candidateHosts(localInterfaces: [LocalInterface]) -> [String] {
        var result: [String] = []
        for item in localInterfaces {
            guard let ip = ipv4ToInt(item.address), let mask = ipv4ToInt(item.netmask), mask != 0 else { continue }
            let network = ip & mask
            let offsets: [UInt32] = [1, 254]
            for offset in offsets {
                let candidate = network | offset
                if (candidate & mask) != network { continue }
                if candidate == ip { continue }
                let text = intToIPv4(candidate)
                if !result.contains(text) { result.append(text) }
            }
        }
        for fallback in commonGateways where !result.contains(fallback) {
            result.append(fallback)
        }
        return result
    }

    /// IPv4 addresses of Wi-Fi / Ethernet interfaces (names starting with "en").
    static func localIPv4Interfaces() -> [LocalInterface] {
        var results: [LocalInterface] = []
        var list: UnsafeMutablePointer<ifaddrs>? = nil
        guard getifaddrs(&list) == 0, let first = list else { return results }
        defer { freeifaddrs(list) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            let entry = current.pointee
            cursor = entry.ifa_next
            guard let addressPointer = entry.ifa_addr, let maskPointer = entry.ifa_netmask else { continue }
            guard addressPointer.pointee.sa_family == UInt8(AF_INET) else { continue }
            let flags = Int32(entry.ifa_flags)
            if (flags & IFF_UP) == 0 || (flags & IFF_LOOPBACK) != 0 { continue }
            let name = String(cString: entry.ifa_name)
            guard name.hasPrefix("en") else { continue }
            guard let address = numericHost(addressPointer), let netmask = numericHost(maskPointer) else { continue }
            results.append(LocalInterface(name: name, address: address, netmask: netmask))
        }
        return results
    }

    private static func numericHost(_ pointer: UnsafeMutablePointer<sockaddr>) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let length = socklen_t(buffer.count)
        let addressLength = socklen_t(pointer.pointee.sa_len)
        let status = getnameinfo(pointer, addressLength, &buffer, length, nil, 0, NI_NUMERICHOST)
        guard status == 0 else { return nil }
        let bytes = buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    static func discover() async -> [DiscoveredRouter] {
        let hosts = candidateHosts(localInterfaces: localIPv4Interfaces())
        var found = await withTaskGroup(of: DiscoveredRouter?.self, returning: [DiscoveredRouter].self) { group in
            for host in hosts {
                group.addTask { await probeHost(host) }
            }
            var collected: [DiscoveredRouter] = []
            for await item in group {
                if let item = item { collected.append(item) }
            }
            return collected
        }
        found.sort { left, right in
            let leftKnown = left.fingerprint != nil
            let rightKnown = right.fingerprint != nil
            if leftKnown != rightKnown { return leftKnown }
            return left.host < right.host
        }
        return found
    }

    private static func probeHost(_ host: String) async -> DiscoveredRouter? {
        for useHTTPS in [false, true] {
            let scheme = useHTTPS ? "https://" : "http://"
            guard let url = URL(string: scheme + host) else { continue }
            if let result = await RouterFingerprinter.probe(baseURL: url) {
                return DiscoveredRouter(host: host, useHTTPS: useHTTPS, fingerprint: result.fingerprint)
            }
        }
        return nil
    }
}
