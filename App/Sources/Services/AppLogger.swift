import Foundation
import SwiftUI
import UIKit

struct AppLogEntry: Identifiable, Hashable {
    let id = UUID()
    let time: String
    let tag: String
    let message: String

    var line: String {
        "[\(time)] [\(tag)] \(message)"
    }
}

@MainActor
final class AppLogger: ObservableObject {
    static let shared = AppLogger()

    @Published private(set) var entries: [AppLogEntry] = []

    private let maxEntries = 300
    private let formatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df
    }()

    private init() {}

    func log(_ tag: String, _ message: String) {
        let safe = Self.redactSecrets(message)
        let entry = AppLogEntry(
            time: formatter.string(from: Date()),
            tag: tag,
            message: safe
        )
        entries.append(entry)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
    }

    func clear() {
        entries.removeAll()
    }

    var formattedDump: String {
        entries.map(\.line).joined(separator: "\n")
    }

    func copyAllToClipboard() {
        UIPasteboard.general.string = formattedDump.isEmpty ? "Логи пустые" : formattedDump
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private static func redactSecrets(_ input: String) -> String {
        var s = input
        let patterns = [
            "Bearer\\s+[A-Za-z0-9._-]+",
            "sb_[A-Za-z0-9._-]+",
            "eyJ[A-Za-z0-9._-]{20,}"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(s.startIndex..., in: s)
                s = regex.stringByReplacingMatches(in: s, range: range, withTemplate: "[REDACTED]")
            }
        }
        return s
    }
}