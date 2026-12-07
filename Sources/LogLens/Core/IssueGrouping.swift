import Foundation

/// One repeated problem: the same app, level, and message shape. A log can
/// contain 20,000 errors but only a handful of distinct issues; this is what
/// makes the Overview useful.
struct IssueGroup: Identifiable, Hashable, Sendable {
    var process: String
    var level: LogLevel
    var signature: String
    var sample: String
    var count: Int
    var lastSeen: Date

    var id: String { "\(process)|\(level.rawValue)|\(signature)" }

    var lastSeenText: String {
        Self.relativeFormatter.localizedString(for: lastSeen, relativeTo: .now)
    }

    nonisolated(unsafe) private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()
}

/// Groups events by app, severity, and a normalized message. Numbers, IDs,
/// paths, and addresses become placeholders so variations of one problem
/// stay together.
enum IssueGrouper {
    static func groups(from events: [LogEvent], limit: Int = 6) -> [IssueGroup] {
        var grouped: [String: IssueGroup] = [:]
        for event in events where event.level.isProblem {
            let process = event.displayProcess.isEmpty ? "Unknown" : event.displayProcess
            let signature = signature(for: event.headline)
            let key = "\(process)|\(event.level.rawValue)|\(signature)"
            if var existing = grouped[key] {
                existing.count += 1
                if event.date > existing.lastSeen {
                    existing.lastSeen = event.date
                    if !event.headline.isEmpty { existing.sample = event.headline }
                }
                grouped[key] = existing
            } else {
                grouped[key] = IssueGroup(process: process, level: event.level, signature: signature,
                                          sample: event.headline, count: 1, lastSeen: event.date)
            }
        }
        return Array(grouped.values)
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.lastSeen > rhs.lastSeen
            }
            .prefix(limit)
            .map { $0 }
    }

    /// Keeps the words and replaces the volatile parts of a message.
    static func signature(for message: String) -> String {
        var text = message.lowercased()
        for (expression, replacement) in patterns {
            text = expression.stringByReplacingMatches(
                in: text,
                range: NSRange(text.startIndex..., in: text),
                withTemplate: replacement)
        }
        text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if text.isEmpty { return "no message" }
        return String(text.prefix(120))
    }

    private static let patterns: [(NSRegularExpression, String)] = [
        (try! NSRegularExpression(pattern: #"\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b"#), "<id>"),
        (try! NSRegularExpression(pattern: #"0x[0-9a-f]+"#), "<hex>"),
        (try! NSRegularExpression(pattern: #"\b[0-9a-f]{12,}\b"#), "<hex>"),
        (try! NSRegularExpression(pattern: #"(?:/users|/applications|/system|/library|/private|/var|/tmp)/\S+"#), "<path>"),
        (try! NSRegularExpression(pattern: #"\b\d{1,3}(?:\.\d{1,3}){3}\b"#), "<address>"),
        (try! NSRegularExpression(pattern: #"\b\d+(?:\.\d+)?\b"#), "<n>"),
    ]
}
