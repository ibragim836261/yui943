import Foundation

enum HostClassifier {
    private static let knownLocalNames = [
        "my.keenetic.net", "router.asus.com", "tplinkwifi.net", "routerlogin.net",
        "miwifi.com", "mwlogin.net", "dlinkrouter", "tendawifi.com", "routerlogin.com"
    ]

    /// True for addresses that normally exist only on the local network.
    static func isPrivateOrLocal(_ rawHost: String) -> Bool {
        let host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if host.isEmpty { return false }
        if host == "localhost" || host.hasSuffix(".local") { return true }
        for name in knownLocalNames where host == name || host.hasSuffix("." + name) { return true }
        if host.contains(":") {
            return host == "::1" || host.hasPrefix("fe80") || host.hasPrefix("fc") || host.hasPrefix("fd")
        }
        if !host.contains(".") { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        for part in parts where part < 0 || part > 255 { return false }
        let first = parts[0]
        let second = parts[1]
        if first == 10 || first == 127 { return true }
        if first == 192 && second == 168 { return true }
        if first == 172 && second >= 16 && second <= 31 { return true }
        if first == 169 && second == 254 { return true }
        if first == 100 && second >= 64 && second <= 127 { return true }
        return false
    }

    /// Warning shown when credentials would travel over plain HTTP to a non-local address.
    static func cleartextWarning(for url: URL?) -> String? {
        guard let url = url, url.scheme?.lowercased() == "http" else { return nil }
        if isPrivateOrLocal(url.host ?? "") { return nil }
        return "Адрес не локальный, а соединение без шифрования (HTTP): пароль могут перехватить. Для удалённого доступа используй HTTPS или VPN."
    }
}
