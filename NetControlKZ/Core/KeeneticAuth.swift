import Foundation
import CryptoKit

/// Keenetic (NDMS) web/RCI login uses a challenge-response scheme:
///   password_hash = SHA256(challenge + MD5(login + ":" + realm + ":" + password))
/// MD5 is required by the router protocol; it is not used for anything else in the app.
enum KeeneticAuth {
    static func passwordHash(login: String, password: String, realm: String, challenge: String) -> String {
        let inner = md5Hex(login + ":" + realm + ":" + password)
        return sha256Hex(challenge + inner)
    }

    static func md5Hex(_ text: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
