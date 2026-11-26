import Foundation

struct MikroTikBlockRule: Equatable {
    let id: String
    let mac: String
    let disabled: Bool
}

/// MikroTik RouterOS 7.1+ driver using the documented REST API (/rest/...).
/// Blocking is a `forward` firewall rule that drops traffic from the device's MAC address.
final class MikroTikAPI: RouterDriver {
    let kind: RouterControlKind = .mikrotikREST
    let supportsSchedules = false

    private let http: RouterHTTPClient
    private let authorization: String

    init(baseURL: URL, username: String, password: String, trustSelfSignedCertificate: Bool) {
        // Credentials go into the Authorization header only; the session delegate gets none.
        self.http = RouterHTTPClient(baseURL: baseURL, username: "", password: "",
                                     trustSelfSignedCertificate: trustSelfSignedCertificate)
        let token = Data("\(username):\(password)".utf8).base64EncodedString()
        self.authorization = "Basic \(token)"
    }

    private func rest(_ path: String, method: String = "GET", json: [String: Any]? = nil) async throws -> Data {
        var headers: [String: String] = ["Authorization": authorization]
        var body: Data? = nil
        if let json = json {
            headers["Content-Type"] = "application/json"
            body = try JSONSerialization.data(withJSONObject: json)
        }
        let response = try await http.send(path: path, method: method, headers: headers, body: body)
        switch response.status {
        case 200...299:
            return response.data
        case 401, 403:
            throw RouterAPIError.authentication
        case 404:
            throw RouterAPIError.notSupported("REST API недоступен: нужен RouterOS 7.1+ и включённая служба www или www-ssl.")
        default:
            throw RouterAPIError.http(response.status, response.text)
        }
    }

    // MARK: - RouterDriver

    func connect() async throws -> String {
        let data = try await rest("/rest/system/resource")
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let board = (object["board-name"] as? String) ?? "MikroTik"
        let version = (object["version"] as? String) ?? ""
        return version.isEmpty ? "MikroTik \(board)" : "MikroTik \(board) · RouterOS \(version)"
    }

    func loadDevices() async throws -> [RouterDevice] {
        let leaseData = try await rest("/rest/ip/dhcp-server/lease")
        let leases = MikroTikParser.objects(from: leaseData)

        let arpData = (try? await rest("/rest/ip/arp")) ?? Data()
        let arpRows = MikroTikParser.objects(from: arpData)

        var wifiRows: [[String: Any]] = []
        let wifiPaths = ["/rest/interface/wifi/registration-table", "/rest/interface/wireless/registration-table"]
        for path in wifiPaths {
            if let data = try? await rest(path) {
                wifiRows.append(contentsOf: MikroTikParser.objects(from: data))
            }
        }

        let ruleData = (try? await rest("/rest/ip/firewall/filter")) ?? Data()
        let rules = MikroTikParser.blockRules(from: MikroTikParser.objects(from: ruleData))
        var blocked = Set<String>()
        for rule in rules where !rule.disabled {
            blocked.insert(rule.mac)
        }
        return MikroTikParser.devices(leases: leases, arp: arpRows, wifi: wifiRows, blockedMACs: blocked)
    }

    func setBlocked(mac rawMAC: String, name: String, blocked: Bool) async throws {
        guard let mac = MACAddress.normalize(rawMAC) else { throw RouterAPIError.missingMAC }
        let before = try await currentRules()
        let mine = before.filter { $0.mac == mac }
        if blocked {
            let alreadyBlocked = mine.contains(where: { !$0.disabled })
            if !alreadyBlocked {
                if let disabledRule = mine.first {
                    _ = try await rest("/rest/ip/firewall/filter/\(disabledRule.id)", method: "PATCH",
                                       json: ["disabled": "false"])
                } else {
                    try await addBlockRule(mac: mac)
                }
            }
        } else {
            for rule in mine {
                _ = try await rest("/rest/ip/firewall/filter/\(rule.id)", method: "DELETE")
            }
        }
        let after = try await currentRules()
        let isBlockedNow = after.contains(where: { $0.mac == mac && !$0.disabled })
        guard isBlockedNow == blocked else { throw RouterAPIError.notConfirmed }
    }

    func loadSchedules() async throws -> [String] {
        return []
    }

    func assignSchedule(_ schedule: String, mac: String, name: String) async throws {
        throw RouterAPIError.notSupported("Расписания для MikroTik в приложении не реализованы. Используй планировщик RouterOS.")
    }

    // MARK: - Helpers

    private func currentRules() async throws -> [MikroTikBlockRule] {
        let data = try await rest("/rest/ip/firewall/filter")
        return MikroTikParser.blockRules(from: MikroTikParser.objects(from: data))
    }

    private func addBlockRule(mac: String) async throws {
        var rule: [String: Any] = [
            "chain": "forward",
            "action": "drop",
            "src-mac-address": mac,
            "comment": "\(MikroTikParser.commentPrefix): \(mac)"
        ]
        // Put the rule first so earlier "accept" rules cannot let the device through.
        rule["place-before"] = "0"
        do {
            _ = try await rest("/rest/ip/firewall/filter", method: "PUT", json: rule)
        } catch RouterAPIError.http(let code, _) where code == 400 {
            // An empty chain has no rule 0 to place before; retry and append instead.
            rule.removeValue(forKey: "place-before")
            _ = try await rest("/rest/ip/firewall/filter", method: "PUT", json: rule)
        }
    }
}

/// Pure parsing helpers (unit-tested without a router). RouterOS REST returns every value as a string.
enum MikroTikParser {
    static let commentPrefix = "LANControl"

    static func objects(from data: Data) -> [[String: Any]] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        if let array = root as? [[String: Any]] { return array }
        if let dict = root as? [String: Any] { return [dict] }
        return []
    }

    static func flag(_ value: Any?) -> Bool {
        if let bool = value as? Bool { return bool }
        if let text = value as? String {
            let lowered = text.lowercased()
            return lowered == "true" || lowered == "yes"
        }
        return false
    }

    private static func text(_ dict: [String: Any], _ keys: [String]) -> String {
        for key in keys {
            if let value = dict[key] as? String, !value.isEmpty { return value }
        }
        return ""
    }

    static func blockRules(from rules: [[String: Any]]) -> [MikroTikBlockRule] {
        var result: [MikroTikBlockRule] = []
        for rule in rules {
            let comment = text(rule, ["comment"])
            guard comment.hasPrefix(commentPrefix) else { continue }
            guard text(rule, ["action"]) == "drop" else { continue }
            guard let id = rule[".id"] as? String, !id.isEmpty else { continue }
            guard let mac = MACAddress.normalize(text(rule, ["src-mac-address"])) else { continue }
            result.append(MikroTikBlockRule(id: id, mac: mac, disabled: flag(rule["disabled"])))
        }
        return result
    }

    static func devices(leases: [[String: Any]], arp: [[String: Any]], wifi: [[String: Any]],
                        blockedMACs: Set<String>) -> [RouterDevice] {
        var wifiMACs = Set<String>()
        for row in wifi {
            if let mac = MACAddress.normalize(text(row, ["mac-address"])) { wifiMACs.insert(mac) }
        }

        var byMAC: [String: RouterDevice] = [:]

        for row in leases {
            guard let mac = MACAddress.normalize(text(row, ["mac-address", "active-mac-address"])) else { continue }
            let status = text(row, ["status"]).lowercased()
            let name = text(row, ["host-name", "comment"])
            let ip = text(row, ["active-address", "address"])
            let connected = status == "bound" || wifiMACs.contains(mac)
            byMAC[mac] = RouterDevice(name: name, mac: mac, ip: ip, isConnected: connected,
                                      isBlocked: blockedMACs.contains(mac))
        }

        for row in arp {
            guard let mac = MACAddress.normalize(text(row, ["mac-address"])) else { continue }
            let status = text(row, ["status"]).lowercased()
            let reachable = status == "reachable" || status == "delay" || status == "probe"
            let ip = text(row, ["address"])
            if let old = byMAC[mac] {
                byMAC[mac] = RouterDevice(name: old.name, mac: mac, ip: old.ip.isEmpty ? ip : old.ip,
                                          isConnected: old.isConnected || reachable,
                                          isBlocked: old.isBlocked)
            } else {
                byMAC[mac] = RouterDevice(name: text(row, ["comment"]), mac: mac, ip: ip,
                                          isConnected: reachable || wifiMACs.contains(mac),
                                          isBlocked: blockedMACs.contains(mac))
            }
        }

        // Devices that are blocked but absent from DHCP/ARP must stay visible so they can be unblocked.
        for mac in blockedMACs where byMAC[mac] == nil {
            byMAC[mac] = RouterDevice(name: "", mac: mac, ip: "", isConnected: false, isBlocked: true)
        }

        var result: [RouterDevice] = []
        for var device in byMAC.values {
            if device.name.isEmpty { device.name = "Устройство \(device.mac.suffix(5))" }
            result.append(device)
        }
        result.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return result
    }
}
