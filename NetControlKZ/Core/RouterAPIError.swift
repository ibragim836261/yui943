import Foundation

enum RouterAPIError: LocalizedError {
    case invalidAddress
    case invalidResponse
    case authentication
    case http(Int, String)
    case noDeviceData
    case missingMAC
    case notConfirmed
    case notSupported(String)

    var errorDescription: String? {
        switch self {
        case .invalidAddress:
            return "Неверный адрес роутера. Примеры: 192.168.1.1 или https://router.example.com"
        case .invalidResponse:
            return "Роутер вернул некорректный ответ."
        case .authentication:
            return "Роутер отклонил логин или пароль."
        case .http(let code, _):
            return "Ошибка роутера (HTTP \(code))."
        case .noDeviceData:
            return "Не удалось получить список устройств через API. Проверь модель и права пользователя."
        case .missingMAC:
            return "У устройства нет корректного MAC-адреса."
        case .notConfirmed:
            return "Роутер не подтвердил изменение. Приложение не отметило действие как успешное."
        case .notSupported(let reason):
            return reason
        }
    }

    /// Human-readable text for any error. Never contains credentials.
    static func describe(_ error: Error) -> String {
        if let apiError = error as? RouterAPIError {
            return apiError.errorDescription ?? "Ошибка роутера."
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .appTransportSecurityRequiresSecureConnection:
                return "iOS заблокировал обычный HTTP к этому адресу. Для адреса в интернете используй HTTPS (или VPN)."
            case .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
                 .serverCertificateHasBadDate, .serverCertificateNotYetValid, .secureConnectionFailed:
                return "Сертификат HTTPS роутера не доверенный. Если это твой роутер, включи «Доверять сертификату роутера» в настройках."
            case .timedOut, .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet,
                 .cannotFindHost, .dnsLookupFailed:
                return "Роутер не отвечает. Проверь адрес, Wi‑Fi и разрешение «Локальная сеть» (Настройки iOS → Приложение → Локальная сеть)."
            default:
                return "Сетевая ошибка: \(urlError.localizedDescription)"
            }
        }
        return error.localizedDescription
    }
}
