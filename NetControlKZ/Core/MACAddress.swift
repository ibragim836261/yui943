import Foundation

/// MAC address helpers. Deliberately written without regular expressions.
enum MACAddress {
    /// Canonical upper-case form "AA:BB:CC:DD:EE:FF", or nil when the text is not a valid MAC.
    /// Accepts ':' or '-' separators (not mixed) and the plain 12-digit form.
    static func normalize(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let chars = Array(text)
        var digits: [Character] = []
        if chars.count == 12 {
            digits = chars
        } else if chars.count == 17 {
            let separator = chars[2]
            guard separator == ":" || separator == "-" else { return nil }
            for index in 0..<17 {
                if index % 3 == 2 {
                    if chars[index] != separator { return nil }
                } else {
                    digits.append(chars[index])
                }
            }
        } else {
            return nil
        }
        guard digits.count == 12 else { return nil }
        for character in digits where !isUpperHex(character) { return nil }
        var parts: [String] = []
        var start = 0
        while start < 12 {
            parts.append(String(digits[start..<(start + 2)]))
            start += 2
        }
        return parts.joined(separator: ":")
    }

    static func isValid(_ raw: String) -> Bool {
        return normalize(raw) != nil
    }

    private static func isUpperHex(_ character: Character) -> Bool {
        guard let ascii = character.asciiValue else { return false }
        return (48...57).contains(ascii) || (65...70).contains(ascii)
    }
}
