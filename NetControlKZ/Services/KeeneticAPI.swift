import Foundation

/// Keenetic / Netcraze (NDMS) driver. Uses the web login (challenge-response + session cookie)
/// and the RCI JSON interface that the router's own web UI uses.
final class KeeneticAPI: RouterDriver {
    let kind: RouterControlKind = .keeneticRCI
    let supportsSchedules = true

    private let http: RouterHTTPClient
    private let username: String
    private let password: String

    init(baseURL: URL, username: String, password: String, trustSelfSignedCertificate: Bool) {
        self.username = username
        self.password = password
        self.http = RouterHTTPClient(baseURL: baseURL, username: username, password: password,
                                     trustSelfSignedCertificate: trustSelfSignedCertificate)
    }

    // MARK: - Session

    /// Logs in with the NDMS challenge-response scheme. Cheap to call repeatedly: when the
    /// session cookie is still valid the router answers 200 right away.
    func authenticate() async throws {
        let probe = try await http.send(path: "/auth")
        if probe.status == 200 { return }
        guard probe.status == 401,
              let realm = probe.header("x-ndm-realm"),
              let challenge = probe.header("x-ndm-challenge") else {
            throw RouterAPIError.notSupported("Адрес отвечает, но это не интерфейс Keenetic (нет /auth с X-NDM-Challenge). Проверь адрес и выбранную модель.")
        }
        let hash = KeeneticAuth.passwordHash(login: username, password: password, realm: realm, challenge: challenge)
        let payload: [String: String] = ["login": username, "password": hash]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let result = try await http.send(path: "/auth", method: "POST",
                                         headers: ["Content-Type": "application/json"], body: body)
        guard result.status == 200 else { throw RouterAPIError.authentication }
    }

    private func rci(_ path: String, method: String = "GET", json: Any? = nil) async throws -> Data {
        var headers: [String: String] = [:]
        var body: Data? = nil
        if let json = json {
            headers["Content-Type"] = "application/json"
            body = try JSONSerialization.data(withJSONObject: json)
        }
        let response = try await http.send(path: path, method: method, headers: headers, body: body)
        if response.status == 401 || response.status == 403 { throw RouterAPIError.authentication }
        guard (200...299).contains(response.status) else {
            throw RouterAPIError.http(response.status, response.text)
        }
        return response.data
    }

    // MARK: - RouterDriver

    func connect() async throws -> String {
        try await authenticate()
        let data = try await rci("/rci/show/version")
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        return KeeneticParser.title(from: object)
    }

    func loadDevices() async throws -> [RouterDevice] {
        try await authenticate()
        let sources: [(path: String, connectedByDefault: Bool)] = [
            ("/rci/show/ip/hotspot", false),
            ("/rci/show/associations", true),
            ("/rci/show/ip/dhcp/bindings", false)
        ]
        var merged: [String: RouterDevice] = [:]
        var successCount = 0
        for source in sources {
            guard let data = try? await rci(source.path) else { continue }
            successCount += 1
            for device in KeeneticParser.devices(from: data, connectedByDefault: source.connectedByDefault) {
                merged[device.id] = KeeneticParser.merge(merged[device.id], device)
            }
        }
        guard successCount > 0 else { throw RouterAPIError.noDeviceData }
        var result: [RouterDevice] = []
        for var device in merged.values {
            if device.name.isEmpty { device.name = "Устройство \(device.mac.suffix(5))" }
            result.append(device)
        }
        result.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return result
    }

    func setBlocked(mac rawMAC: String, name: String, blocked: Bool) async throws {
        guard let mac = MACAddress.normalize(rawMAC) else { throw RouterAPIError.missingMAC }
        try await authenticate()
        var hostCommand: [String: Any] = ["mac": mac.lowercased()]
        hostCommand[blocked ? "deny" : "permit"] = true
        try await applyHostCommand(hostCommand, mac: mac, name: name)
        let verify = try await rci("/rci/show/ip/hotspot")
        let hosts = KeeneticParser.devices(from: verify, connectedByDefault: false)
        guard let host = hosts.first(where: { $0.id == mac }), host.isBlocked == blocked else {
            throw RouterAPIError.notConfirmed
        }
    }

    func loadSchedules() async throws -> [String] {
        try await authenticate()
        let data = try await rci("/rci/schedule")
        return KeeneticParser.scheduleNames(from: data)
    }

    func assignSchedule(_ schedule: String, mac rawMAC: String, name: String) async throws {
        guard let mac = MACAddress.normalize(rawMAC) else { throw RouterAPIError.missingMAC }
        try await authenticate()
        let hostCommand: [String: Any] = ["mac": mac.lowercased(), "schedule": schedule]
        try await applyHostCommand(hostCommand, mac: mac, name: name)
        let verify = try await rci("/rci/show/ip/hotspot")
        guard let object = try? JSONSerialization.jsonObject(with: verify),
              let host = KeeneticParser.hostDictionary(for: mac, in: object),
              (host["schedule"] as? String) == schedule else {
            throw RouterAPIError.notConfirmed
        }
    }

    /// Registers the host, applies one `ip hotspot host` command and saves the configuration.
    /// This is the same batch the Keenetic web UI posts to /rci/.
    private func applyHostCommand(_ hostCommand: [String: Any], mac: String, name: String) async throws {
        let knownHost: [String: Any] = ["name": name.isEmpty ? "LANControl" : name, "mac": mac.lowercased()]
        let known: [String: Any] = ["known": ["host": knownHost]]
        let hotspot: [String: Any] = ["ip": ["hotspot": ["host": hostCommand]]]
        let emptySave: [String: Any] = [:]
        let save: [String: Any] = ["system": ["configuration": ["save": emptySave]]]
        let batch: [[String: Any]] = [known, hotspot, save]
        _ = try await rci("/rci/", method: "POST", json: batch)
    }
}

/// Pure parsing helpers (unit-tested without a router).
enum KeeneticParser {
    static func title(from object: [String: Any]) -> String {
        for key in ["description", "model", "title"] {
            if let text = object[key] as? String, !text.isEmpty { return text }
        }
        return "Keenetic"
    }

    static func devices(from data: Data, connectedByDefault: Bool) -> [RouterDevice] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var found: [String: RouterDevice] = [:]
        collect(root, connectedByDefault: connectedByDefault, into: &found)
        return Array(found.values)
    }

    static func merge(_ old: RouterDevice?, _ new: RouterDevice) -> RouterDevice {
        guard let old = old else { return new }
        return RouterDevice(
            name: old.name.isEmpty ? new.name : old.name,
            mac: new.mac,
            ip: new.ip.isEmpty ? old.ip : new.ip,
            isConnected: old.isConnected || new.isConnected,
            isBlocked: old.isBlocked || new.isBlocked
        )
    }

    private static func collect(_ value: Any, connectedByDefault: Bool, into found: inout [String: RouterDevice]) {
        if let array = value as? [Any] {
            for item in array {
                collect(item, connectedByDefault: connectedByDefault, into: &found)
            }
            return
        }
        guard let dict = value as? [String: Any] else { return }
        if let device = parseDevice(from: dict, connectedByDefault: connectedByDefault) {
            found[device.id] = merge(found[device.id], device)
        }
        for (key, child) in dict {
            if let childDict = child as? [String: Any], MACAddress.isValid(key) {
                var augmented = childDict
                augmented["mac"] = key
                if let device = parseDevice(from: augmented, connectedByDefault: connectedByDefault) {
                    found[device.id] = merge(found[device.id], device)
                }
            }
            collect(child, connectedByDefault: connectedByDefault, into: &found)
        }
    }

    private static func parseDevice(from dict: [String: Any], connectedByDefault: Bool) -> RouterDevice? {
        var lower: [String: Any] = [:]
        for (key, value) in dict {
            lower[key.lowercased()] = value
        }
        var mac: String? = nil
        for key in ["mac", "macaddress", "hwaddr", "hardwareaddress"] {
            if let text = lower[key] as? String, let normalized = MACAddress.normalize(text) {
                mac = normalized
                break
            }
        }
        guard let foundMAC = mac else { return nil }
        let name = firstString(in: lower, keys: ["name", "hostname", "description"])
        var ip = firstString(in: lower, keys: ["ip", "address", "ipaddress"])
        if ip == "0.0.0.0" { ip = "" }
        let connected = firstBool(in: lower, keys: ["active", "connected", "online"]) ?? connectedByDefault
        let access = (lower["access"] as? String)?.lowercased() ?? ""
        let denied = (lower["deny"] as? Bool) == true || (lower["blocked"] as? Bool) == true || access == "deny"
        let permitted = (lower["permit"] as? Bool) == true || access == "permit"
        return RouterDevice(name: name, mac: foundMAC, ip: ip, isConnected: connected,
                            isBlocked: denied && !permitted)
    }

    private static func firstString(in dict: [String: Any], keys: [String]) -> String {
        for key in keys {
            if let text = dict[key] as? String, !text.isEmpty { return text }
        }
        return ""
    }

    private static func firstBool(in dict: [String: Any], keys: [String]) -> Bool? {
        for key in keys {
            if let flag = dict[key] as? Bool { return flag }
        }
        return nil
    }

    /// Finds the dictionary that describes `mac` (a "mac" field, or an object keyed by the MAC).
    static func hostDictionary(for mac: String, in value: Any) -> [String: Any]? {
        if let array = value as? [Any] {
            for item in array {
                if let found = hostDictionary(for: mac, in: item) { return found }
            }
            return nil
        }
        guard let dict = value as? [String: Any] else { return nil }
        if let text = dict["mac"] as? String, MACAddress.normalize(text) == mac { return dict }
        for (key, child) in dict {
            if MACAddress.normalize(key) == mac, let childDict = child as? [String: Any] { return childDict }
            if let found = hostDictionary(for: mac, in: child) { return found }
        }
        return nil
    }

    static func scheduleNames(from data: Data) -> [String] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var names = Set<String>()
        // GET /rci/schedule returns the schedule branch; its direct object keys are schedule names.
        if let dict = root as? [String: Any] {
            for (key, child) in dict where child is [String: Any] && !key.isEmpty {
                names.insert(key)
            }
        }
        collectNames(root, into: &names)
        return names.sorted()
    }

    private static func collectNames(_ value: Any, into names: inout Set<String>) {
        if let dict = value as? [String: Any] {
            if let name = dict["name"] as? String, !name.isEmpty { names.insert(name) }
            for child in dict.values {
                collectNames(child, into: &names)
            }
        } else if let array = value as? [Any] {
            for item in array {
                collectNames(item, into: &names)
            }
        }
    }
}
