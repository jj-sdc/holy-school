import CryptoKit
import Foundation

enum TOTPError: LocalizedError {
    case emptySecret
    case invalidBase32

    var errorDescription: String? {
        switch self {
        case .emptySecret:
            return "Секретный ключ TOTP не задан"
        case .invalidBase32:
            return "Некорректный формат Base32-ключа"
        }
    }
}

struct TOTPGenerator {
    static let defaultPeriod = 30
    static let defaultDigits = 6

    /// Извлекает чистый Base32-ключ, даже если пользователь вставил полную ссылку otpauth://
    static func normalizeSecret(_ rawInput: String) -> String {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("otpauth://"),
           let components = URLComponents(string: trimmed),
           let secret = components.queryItems?.first(where: { $0.name.lowercased() == "secret" })?.value {
            return secret.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    static func generateCode(
        secret rawSecret: String,
        date: Date = Date(),
        period: Int = defaultPeriod,
        digits: Int = defaultDigits
    ) throws -> String {
        let cleaned = normalizeSecret(rawSecret)
        guard !cleaned.isEmpty else {
            throw TOTPError.emptySecret
        }

        let secretData = try decodeBase32(cleaned)
        let counter = UInt64(floor(date.timeIntervalSince1970 / Double(period)))
        var bigEndianCounter = counter.bigEndian
        let counterData = Data(bytes: &bigEndianCounter, count: MemoryLayout<UInt64>.size)

        let key = SymmetricKey(data: secretData)
        let hmac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: counterData, using: key))

        let offset = Int(hmac[hmac.count - 1] & 0x0F)
        let truncatedHash: UInt32 =
            ((UInt32(hmac[offset]) & 0x7F) << 24) |
            ((UInt32(hmac[offset + 1]) & 0xFF) << 16) |
            ((UInt32(hmac[offset + 2]) & 0xFF) << 8) |
            (UInt32(hmac[offset + 3]) & 0xFF)

        var modulo: UInt32 = 1
        for _ in 0..<digits {
            modulo *= 10
        }

        let code = truncatedHash % modulo
        return String(format: "%0*u", digits, code)
    }

    static func secondsRemaining(at date: Date = Date(), period: Int = defaultPeriod) -> Int {
        let elapsed = Int(floor(date.timeIntervalSince1970)) % period
        return period - elapsed
    }

    private static func decodeBase32(_ input: String) throws -> Data {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var lookup: [Character: UInt32] = [:]
        for (index, char) in alphabet.enumerated() {
            lookup[char] = UInt32(index)
        }

        let sanitized = input
            .uppercased()
            .filter { $0 != " " && $0 != "-" && $0 != "=" }

        guard !sanitized.isEmpty else {
            throw TOTPError.emptySecret
        }

        var buffer: UInt32 = 0
        var bitsLeft = 0
        var output = Data()

        for char in sanitized {
            guard let value = lookup[char] else {
                throw TOTPError.invalidBase32
            }
            buffer = (buffer << 5) | value
            bitsLeft += 5

            if bitsLeft >= 8 {
                bitsLeft -= 8
                let byte = UInt8((buffer >> bitsLeft) & 0xFF)
                output.append(byte)
            }
        }

        guard !output.isEmpty else {
            throw TOTPError.invalidBase32
        }
        return output
    }
}