import Foundation

/// How the app can actually talk to a router. Only kinds backed by a real implementation exist here.
enum RouterControlKind: String, Codable {
    case keeneticRCI
    case mikrotikREST
    case webPanelOnly

    var title: String {
        switch self {
        case .keeneticRCI: return "API (Keenetic RCI)"
        case .mikrotikREST: return "API (MikroTik REST)"
        case .webPanelOnly: return "Только веб-панель"
        }
    }

    var capabilities: String {
        switch self {
        case .keeneticRCI:
            return "Вход, список клиентов, блокировка и разблокировка, расписания."
        case .mikrotikREST:
            return "Вход, список клиентов (DHCP/ARP), блокировка и разблокировка правилом firewall по MAC. Расписания не поддерживаются."
        case .webPanelOnly:
            return "Приложение открывает веб-панель роутера. Список клиентов и блокировка делаются в самой панели."
        }
    }

    var canControlDevices: Bool {
        return self != .webPanelOnly
    }
}

struct RouterSettings: Codable {
    var host = "192.168.1.1"
    var username = "admin"
    var modelName = ""
    var brand: RouterBrand = .auto
    var provider = "Beeline Kazakhstan"
    var useHTTPS = false
    var trustSelfSignedCertificate = false

    enum CodingKeys: String, CodingKey {
        case host, username, modelName, brand, provider, useHTTPS, trustSelfSignedCertificate
    }

    init() {}

    // Tolerant decoding: settings saved by older versions (missing keys, unknown brand) still load.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        host = try container.decodeIfPresent(String.self, forKey: .host) ?? "192.168.1.1"
        username = try container.decodeIfPresent(String.self, forKey: .username) ?? "admin"
        modelName = try container.decodeIfPresent(String.self, forKey: .modelName) ?? ""
        if let decodedBrand = try? container.decodeIfPresent(RouterBrand.self, forKey: .brand) {
            brand = decodedBrand
        } else {
            brand = .auto
        }
        provider = try container.decodeIfPresent(String.self, forKey: .provider) ?? "Beeline Kazakhstan"
        useHTTPS = try container.decodeIfPresent(Bool.self, forKey: .useHTTPS) ?? false
        trustSelfSignedCertificate = try container.decodeIfPresent(Bool.self, forKey: .trustSelfSignedCertificate) ?? false
    }

    var baseURL: URL? {
        let raw = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let normalized = raw.contains("://") ? raw : "\(useHTTPS ? "https" : "http")://\(raw)"
        guard let url = URL(string: normalized),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { return nil }
        return url
    }

    var selectedModel: RouterModel? {
        return popularRouterModels.first(where: { $0.name == modelName })
    }

    /// The explicit brand, or the brand of the selected catalogue model when set to auto-detect.
    var effectiveBrand: RouterBrand {
        if brand != .auto { return brand }
        return selectedModel?.brand ?? .auto
    }
}

enum RouterBrand: String, CaseIterable, Codable, Identifiable {
    case auto = "Автоопределение"
    case keenetic = "Keenetic / Netcraze"
    case huawei = "Huawei / OptiXstar"
    case zte = "ZTE"
    case tpLink = "TP-Link"
    case asus = "ASUS"
    case mikrotik = "MikroTik"
    case xiaomi = "Xiaomi"
    case dLink = "D-Link"
    case nokia = "Nokia"
    case fiberHome = "FiberHome"
    case sercomm = "Sercomm"
    case sagemcom = "Sagemcom"
    case tenda = "Tenda"
    case mercusys = "Mercusys"
    case netis = "Netis"
    case ubiquiti = "Ubiquiti"
    case zyxel = "Zyxel"
    case cudy = "Cudy"
    case totolink = "Totolink"
    case linkSys = "Linksys"
    case h3c = "H3C"
    case ruijie = "Ruijie"
    case netgear = "Netgear"
    case cisco = "Cisco"

    var id: String { rawValue }

    /// The control interface that is really implemented for this brand.
    var controlKind: RouterControlKind {
        switch self {
        case .keenetic: return .keeneticRCI
        case .mikrotik: return .mikrotikREST
        default: return .webPanelOnly
        }
    }

    var compatibilityNote: String {
        switch self {
        case .keenetic:
            return "Реализован API (RCI): вход через challenge-response, список клиентов, блокировка и разблокировка с перечитыванием состояния, расписания. Написано по документации Keenetic; на реальном роутере автором не проверялось."
        case .mikrotik:
            return "Реализован REST API RouterOS 7.1+: список клиентов (DHCP/ARP/Wi‑Fi), блокировка правилом firewall по MAC. Нужны включённая служба www или www-ssl и пользователь с правами REST. На RouterOS 6 API недоступен. На реальном роутере автором не проверялось."
        case .zte:
            return "Только веб-панель. У ZXHN серий F/H нет документированного API, поэтому автоматический список и блокировка не реализованы: поддержка не имитируется. Приложение узнаёт ZTE по странице входа и помогает войти: Basic/Digest-пароль подставляется сам, для форм есть кнопка «Автозаполнение»."
        default:
            return "Распознаётся и открывается во встроенной веб-панели. API управления для этой марки не реализован: список клиентов и блокировка выполняются в панели роутера."
        }
    }
}

struct RouterModel: Identifiable {
    let name: String
    let brand: RouterBrand
    var id: String { name }
    var controlKind: RouterControlKind { brand.controlKind }
}

struct RouterDevice: Identifiable, Codable, Equatable {
    var id: String { mac.uppercased() }
    var name: String
    var mac: String
    var ip: String
    var isConnected: Bool
    var isBlocked: Bool
}

struct CompatibilityEntry: Identifiable {
    let brand: String
    let level: String
    let details: String
    var id: String { brand }
}

enum AppLanguage: String, CaseIterable, Identifiable {
    case russian = "Русский"
    case kazakh = "Қазақша"
    case english = "English"
    var id: String { rawValue }
}

let kazakhstanProviders = [
    "Beeline Kazakhstan", "Казахтелеком", "Tele2 / Altel", "AlmaTV",
    "Transtelecom", "Freedom Telecom", "Другой провайдер"
]

// Commonly used consumer-router / ISP-CPE model families. The catalogue only helps to pick
// the right manufacturer profile; it does NOT imply that a model exposes a control API.
// What the app can really do is defined by `RouterBrand.controlKind`.
let popularRouterModels: [RouterModel] = [
    // ZTE — common ISP optical terminals and home gateways
    .init(name: "ZXHN F660", brand: .zte),
    .init(name: "ZXHN F670L", brand: .zte),
    .init(name: "ZXHN F680", brand: .zte),
    .init(name: "ZXHN F688", brand: .zte),
    .init(name: "ZXHN F690", brand: .zte),
    .init(name: "ZXHN F8648P", brand: .zte),
    .init(name: "ZXHN H298A", brand: .zte),
    .init(name: "ZXHN H3601P", brand: .zte),
    .init(name: "ZXHN F600W", brand: .zte),
    .init(name: "ZXHN F609", brand: .zte),
    .init(name: "ZXHN H108N", brand: .zte),
    .init(name: "MF286R", brand: .zte),
    .init(name: "MC801A", brand: .zte),

    // Huawei
    .init(name: "EchoLife HG8245H", brand: .huawei),
    .init(name: "EchoLife HG8245Q2", brand: .huawei),
    .init(name: "EchoLife HG8145V5", brand: .huawei),
    .init(name: "EchoLife HG8145X6", brand: .huawei),
    .init(name: "EchoLife EG8145V5", brand: .huawei),
    .init(name: "B535-232", brand: .huawei),
    .init(name: "WiFi AX3 WS7200", brand: .huawei),
    .init(name: "B311-221", brand: .huawei),
    .init(name: "HG8310M", brand: .huawei),

    // TP-Link
    .init(name: "Archer C6", brand: .tpLink),
    .init(name: "Archer C7", brand: .tpLink),
    .init(name: "Archer AX10", brand: .tpLink),
    .init(name: "Archer AX20", brand: .tpLink),
    .init(name: "Archer AX23", brand: .tpLink),
    .init(name: "Archer AX55", brand: .tpLink),
    .init(name: "Archer AX73", brand: .tpLink),
    .init(name: "TL-WR841N", brand: .tpLink),
    .init(name: "Archer C80", brand: .tpLink),
    .init(name: "TL-WR740N", brand: .tpLink),
    .init(name: "Deco X20", brand: .tpLink),

    // ASUS
    .init(name: "RT-AC68U", brand: .asus),
    .init(name: "RT-AX58U", brand: .asus),
    .init(name: "RT-AX86U", brand: .asus),
    .init(name: "RT-AX88U", brand: .asus),
    .init(name: "RT-AX53U", brand: .asus),
    .init(name: "ZenWiFi XT8", brand: .asus),

    // Keenetic / Netcraze
    .init(name: "Hopper (KN-3810)", brand: .keenetic),
    .init(name: "Giga (KN-1011)", brand: .keenetic),
    .init(name: "Extra (KN-1713)", brand: .keenetic),
    .init(name: "Viva (KN-1910)", brand: .keenetic),
    .init(name: "Ultra (KN-1811)", brand: .keenetic),
    .init(name: "Air (KN-1613)", brand: .keenetic),
    .init(name: "Start (KN-1111)", brand: .keenetic),

    // Xiaomi
    .init(name: "Mi Router 4A Gigabit Edition", brand: .xiaomi),
    .init(name: "Xiaomi Router AX1800", brand: .xiaomi),
    .init(name: "Xiaomi Router AX3000", brand: .xiaomi),
    .init(name: "Xiaomi Router AX3600", brand: .xiaomi),
    .init(name: "Redmi Router AX6000", brand: .xiaomi),
    .init(name: "Mi Router 4C", brand: .xiaomi),

    // D-Link
    .init(name: "DIR-825", brand: .dLink),
    .init(name: "DIR-842", brand: .dLink),
    .init(name: "DIR-X1560", brand: .dLink),
    .init(name: "DIR-615", brand: .dLink),
    .init(name: "DIR-300", brand: .dLink),

    // Netgear
    .init(name: "Nighthawk R7000", brand: .netgear),
    .init(name: "Nighthawk RAX50", brand: .netgear),
    .init(name: "Nighthawk RAX80", brand: .netgear),
    .init(name: "Orbi RBK50", brand: .netgear),

    // Tenda
    .init(name: "AC10U", brand: .tenda),
    .init(name: "AC23", brand: .tenda),
    .init(name: "RX3", brand: .tenda),
    .init(name: "N301", brand: .tenda),

    // Mercusys
    .init(name: "MR30G", brand: .mercusys),
    .init(name: "MR70X", brand: .mercusys),
    .init(name: "MW325R", brand: .mercusys),

    // MikroTik
    .init(name: "hAP ac²", brand: .mikrotik),
    .init(name: "hAP ax²", brand: .mikrotik),
    .init(name: "hAP ax³", brand: .mikrotik),
    .init(name: "hEX (RB750Gr3)", brand: .mikrotik),
    .init(name: "RB5009UG+S+IN", brand: .mikrotik),

    // Cisco
    .init(name: "RV340", brand: .cisco),
    .init(name: "RV160", brand: .cisco),
    .init(name: "RV260", brand: .cisco),

    // Linksys
    .init(name: "EA7500", brand: .linkSys),
    .init(name: "EA8500", brand: .linkSys),
    .init(name: "E5600", brand: .linkSys),
    .init(name: "WRT3200ACM", brand: .linkSys),

    // Other widely deployed brands
    .init(name: "G-2425G-A", brand: .nokia),
    .init(name: "G-140W-C", brand: .nokia),
    .init(name: "AN5506-04", brand: .fiberHome),
    .init(name: "Armor G5", brand: .zyxel),
    .init(name: "VMG3312-T20A", brand: .zyxel),
    .init(name: "UniFi Dream Router", brand: .ubiquiti),
    .init(name: "EdgeRouter X (ER-X)", brand: .ubiquiti),
    .init(name: "F@st 3686", brand: .sagemcom),
    .init(name: "F@st 5366", brand: .sagemcom),
    .init(name: "N2", brand: .netis),
    .init(name: "WR1300", brand: .cudy),
    .init(name: "A3002RU", brand: .totolink)
]

enum RouterCatalog {
    static func models(for brand: RouterBrand) -> [RouterModel] {
        return popularRouterModels.filter { $0.brand == brand }
    }

    /// One entry per brand that has models in the catalogue; the text states what is really implemented.
    static func entries() -> [CompatibilityEntry] {
        var result: [CompatibilityEntry] = []
        for brand in RouterBrand.allCases where brand != .auto {
            let count = models(for: brand).count
            if count == 0 { continue }
            result.append(CompatibilityEntry(brand: "\(brand.rawValue) (\(count))",
                                             level: brand.controlKind.title,
                                             details: brand.compatibilityNote))
        }
        return result
    }
}

var routerCompatibility: [CompatibilityEntry] {
    return RouterCatalog.entries()
}
