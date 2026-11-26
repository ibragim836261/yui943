import Foundation

/// Result of recognising a router's vendor from its web interface. This is only used to
/// suggest a profile; it never enables API control by itself.
struct RouterFingerprint: Equatable {
    let brand: RouterBrand
    let evidence: String
}

struct RouterProbeResult {
    let fingerprint: RouterFingerprint?
}

enum RouterFingerprinter {
    private struct Rule {
        let brand: RouterBrand
        let markers: [String]
    }

    // Order matters: brands that have an API driver come first.
    private static let rules: [Rule] = [
        Rule(brand: .keenetic, markers: ["keenetic", "netcraze", "x-ndm-realm", "x-ndm-challenge"]),
        Rule(brand: .mikrotik, markers: ["mikrotik", "routeros", "webfig"]),
        Rule(brand: .zte, markers: ["zxhn", "zxv10", "zte", "frm_username"]),
        Rule(brand: .huawei, markers: ["huawei", "echolife", "optixstar", "hilink"]),
        Rule(brand: .tpLink, markers: ["tp-link", "tplinkwifi", "tplinkap", "tplinkdeco"]),
        Rule(brand: .asus, markers: ["asuswrt", "router.asus.com", "asus"]),
        Rule(brand: .xiaomi, markers: ["miwifi", "xiaomi", "redmi"]),
        Rule(brand: .dLink, markers: ["d-link", "dlink", "dlinkrouter"]),
        Rule(brand: .netgear, markers: ["netgear", "routerlogin"]),
        Rule(brand: .tenda, markers: ["tenda", "tendawifi"]),
        Rule(brand: .mercusys, markers: ["mercusys", "mwlogin"]),
        Rule(brand: .linkSys, markers: ["linksys"]),
        Rule(brand: .nokia, markers: ["nokia"]),
        Rule(brand: .zyxel, markers: ["zyxel"]),
        Rule(brand: .cisco, markers: ["cisco"]),
        Rule(brand: .ubiquiti, markers: ["unifi", "ubiquiti", "ubnt", "edgeos"]),
        Rule(brand: .fiberHome, markers: ["fiberhome"]),
        Rule(brand: .sagemcom, markers: ["sagemcom"]),
        Rule(brand: .sercomm, markers: ["sercomm"]),
        Rule(brand: .netis, markers: ["netis"]),
        Rule(brand: .cudy, markers: ["cudy"]),
        Rule(brand: .totolink, markers: ["totolink"]),
        Rule(brand: .h3c, markers: ["h3c"]),
        Rule(brand: .ruijie, markers: ["ruijie", "reyee"])
    ]

    /// Pure function: matches vendor markers in the HTTP headers and in the start page.
    static func identify(headers: [String: String], body: String) -> RouterFingerprint? {
        var lines: [String] = []
        for (key, value) in headers {
            lines.append(key + ": " + value)
        }
        let haystack = (lines.joined(separator: "\n") + "\n" + body).lowercased()
        for rule in rules {
            for marker in rule.markers where containsToken(haystack, marker) {
                return RouterFingerprint(brand: rule.brand, evidence: marker)
            }
        }
        return nil
    }

    /// True when `token` appears delimited by non-alphanumeric characters (or text edges).
    static func containsToken(_ haystack: String, _ token: String) -> Bool {
        var searchStart = haystack.startIndex
        while searchStart < haystack.endIndex,
              let found = haystack.range(of: token, range: searchStart..<haystack.endIndex) {
            let beforeOK: Bool
            if found.lowerBound == haystack.startIndex {
                beforeOK = true
            } else {
                let previous = haystack[haystack.index(before: found.lowerBound)]
                beforeOK = !(previous.isLetter || previous.isNumber)
            }
            let afterOK: Bool
            if found.upperBound == haystack.endIndex {
                afterOK = true
            } else {
                let next = haystack[found.upperBound]
                afterOK = !(next.isLetter || next.isNumber)
            }
            if beforeOK && afterOK { return true }
            searchStart = found.upperBound
        }
        return false
    }

    /// Opens the router's start page WITHOUT sending any credentials and tries to recognise
    /// the vendor. Returns nil when the address does not answer at all.
    static func probe(baseURL: URL) async -> RouterProbeResult? {
        let client = RouterHTTPClient(baseURL: baseURL, username: "", password: "",
                                      trustSelfSignedCertificate: true, timeout: 4)
        guard let root = try? await client.send(path: "/") else { return nil }
        let body = String(decoding: root.data.prefix(65536), as: UTF8.self)
        if let found = identify(headers: root.headers, body: body) {
            return RouterProbeResult(fingerprint: found)
        }
        if let auth = try? await client.send(path: "/auth"), auth.header("x-ndm-challenge") != nil {
            let keenetic = RouterFingerprint(brand: .keenetic, evidence: "X-NDM-Challenge")
            return RouterProbeResult(fingerprint: keenetic)
        }
        let query = [URLQueryItem(name: "isTest", value: "false"),
                     URLQueryItem(name: "cmd", value: "wa_inner_version")]
        if let goform = try? await client.send(path: "/goform/goform_get_cmd_process", query: query),
           goform.status == 200, goform.text.contains("wa_inner_version") {
            let zte = RouterFingerprint(brand: .zte, evidence: "goform")
            return RouterProbeResult(fingerprint: zte)
        }
        return RouterProbeResult(fingerprint: nil)
    }
}
