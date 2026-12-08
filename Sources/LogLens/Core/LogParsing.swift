import Foundation

/// Parses the JSON-lines output of `log stream` and `log show`
/// (`--style ndjson`) into LogEvents.
enum LogParser {
    /// Parses one JSON object. Unknown or malformed lines return nil.
    static func event(fromJSONLine line: String) -> LogEvent? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        guard let timestamp = value(object["timestamp"]) as? String,
              let date = LogDateParser.date(from: timestamp)
        else { return nil }

        let messageType = (value(object["messageType"]) as? String) ?? "Default"
        let level: LogLevel
        switch messageType.lowercased() {
        case "fault": level = .fault
        case "error": level = .error
        case "debug": level = .debug
        case "info", "default": level = .info
        default: level = .info
        }

        let path = (value(object["processImagePath"]) as? String) ?? ""
        let process = path.isEmpty ? "Unknown" : (path as NSString).lastPathComponent
        let message = (value(object["eventMessage"]) as? String)
            ?? (value(object["formatString"]) as? String)
            ?? ""

        var event = LogEvent(date: date, level: level, process: process, message: message)
        event.origin = .macOS
        event.subsystem = (value(object["subsystem"]) as? String) ?? ""
        event.category = (value(object["category"]) as? String) ?? ""
        event.processID = integer(object["processID"]) ?? 0
        event.threadID = integer(object["threadID"]) ?? 0
        let sender = (value(object["senderImagePath"]) as? String) ?? ""
        event.senderImage = sender
        event.raw = trimmed
        event.isDetail = messageType.lowercased() == "info" || messageType.lowercased() == "debug"
        return event
    }

    /// Parses a whole JSON-lines document, skipping bad lines.
    static func events(fromJSONLines text: String) -> [LogEvent] {
        text.split(separator: "\n", omittingEmptySubsequences: true).compactMap { event(fromJSONLine: String($0)) }
    }

    /// JSONSerialization uses NSNull for null; treat that as missing.
    static func value(_ any: Any?) -> Any? {
        guard let any, !(any is NSNull) else { return nil }
        return any
    }

    static func integer(_ any: Any?) -> Int? {
        switch value(any) {
        case let number as NSNumber: return number.intValue
        case let string as String: return Int(string)
        default: return nil
        }
    }

    static func string(_ any: Any?) -> String {
        switch value(any) {
        case let string as String: return string
        case let number as NSNumber: return number.stringValue
        default: return ""
        }
    }
}

/// Date parsing for both log systems. DateFormatter handles the six- and
/// seven-digit fractions each one uses; a lock keeps shared formatters safe
/// when live streaming and history parse at the same time.
enum LogDateParser {
    private static let lock = NSLock()
    private static let formatters: [DateFormatter] = [
        "yyyy-MM-dd HH:mm:ss.SSSZZZ",
        "yyyy-MM-dd HH:mm:ss.SSSZZZZZ",
        "yyyy-MM-dd'T'HH:mm:ss.SSSZZZZZ",
        "yyyy-MM-dd'T'HH:mm:ss.SSSZZZ",
        "yyyy-MM-dd HH:mm:ss.SSS Z",
        "yyyy-MM-dd HH:mm:ss",
        "yyyy-MM-dd'T'HH:mm:ss",
        "M/d/yyyy h:mm:ss a",
        "d/M/yyyy h:mm:ss a",
        "M/d/yy h:mm:ss a",
        "d/M/yy h:mm:ss a",
        "M/d/yyyy H:mm:ss",
        "d/M/yyyy H:mm:ss",
        "yyyy-MM-dd",
    ].map { format in
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = format
        return formatter
    }

    static func date(from text: String) -> Date? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        trimmed = normalizeFraction(trimmed)
        trimmed = trimmed.replacingOccurrences(of: " +", with: "+")
        lock.lock()
        defer { lock.unlock() }
        for formatter in formatters {
            if let date = formatter.date(from: trimmed) { return date }
        }
        return nil
    }

    /// DateFormatter only needs three fractional digits. macOS logs use six,
    /// crash reports use two or four.
    private static func normalizeFraction(_ text: String) -> String {
        guard let dot = text.firstIndex(of: ".") else { return text }
        var end = text.index(after: dot)
        while end < text.endIndex, text[end].isNumber { end = text.index(after: end) }
        let digits = text[text.index(after: dot)..<end]
        guard !digits.isEmpty, end > text.index(after: dot) else { return text }
        let three = String(digits.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
        return text.replacingCharacters(in: text.index(after: dot)..<end, with: three)
    }
}

/// Builds an NSPredicate string and the `log` arguments for a filter.
struct LogQuery: Equatable, Sendable {
    var text: String = ""
    var process: String = ""
    var subsystem: String = ""
    var category: String = ""
    var custom: String = ""
    var scope: LogScope = .standard
    var range: DateRangePreset = .lastHour

    /// Text is matched by the `log` tool for history, and in memory for a
    /// live stream (so typing does not restart the stream).
    func predicate(includingText: Bool) -> String? {
        var parts: [String] = []
        if let scopePredicate = scope.predicate { parts.append("(\(scopePredicate))") }
        if includingText, !text.trimmed.isEmpty {
            let needle = Self.escape(text.trimmed)
            parts.append("(eventMessage CONTAINS[c] \"\(needle)\" OR process CONTAINS[c] \"\(needle)\")")
        }
        if !process.trimmed.isEmpty {
            parts.append("(process == \"\(Self.escape(process.trimmed))\")")
        }
        if !subsystem.trimmed.isEmpty {
            parts.append("(subsystem == \"\(Self.escape(subsystem.trimmed))\")")
        }
        if !category.trimmed.isEmpty {
            parts.append("(category == \"\(Self.escape(category.trimmed))\")")
        }
        if !custom.trimmed.isEmpty {
            parts.append("(\(custom.trimmed))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " AND ")
    }

    func streamArguments() -> [String] {
        var arguments = ["stream", "--style", "ndjson"]
        if scope.includeDebug {
            arguments += ["--info", "--debug"]
        } else if scope.includeInfo {
            arguments += ["--info"]
        }
        if let predicate = predicate(includingText: false) {
            arguments += ["--predicate", predicate]
        }
        return arguments
    }

    func historyArguments(archive: URL? = nil, includingText: Bool = true) -> [String] {
        var arguments = ["show", "--style", "ndjson", "--no-pager"]
        if let archive {
            arguments += ["--archive", archive.path]
        } else {
            arguments += ["--last", range.logValue]
        }
        if scope.includeDebug {
            arguments += ["--info", "--debug"]
        } else if scope.includeInfo {
            arguments += ["--info"]
        }
        if let predicate = predicate(includingText: includingText) {
            arguments += ["--predicate", predicate]
        }
        return arguments
    }

    /// A free-text match used on events already in memory. Checks fields in
    /// order and stops at the first hit; no temporary haystack string.
    func matchesLocally(_ event: LogEvent) -> Bool {
        if !process.trimmed.isEmpty,
           !event.process.localizedCaseInsensitiveContains(process.trimmed) { return false }
        if !subsystem.trimmed.isEmpty,
           !event.subsystem.localizedCaseInsensitiveContains(subsystem.trimmed) { return false }
        let needle = text.trimmed
        guard !needle.isEmpty else { return true }
        if event.message.localizedCaseInsensitiveContains(needle) { return true }
        if event.process.localizedCaseInsensitiveContains(needle) { return true }
        if event.subsystem.localizedCaseInsensitiveContains(needle) { return true }
        if event.category.localizedCaseInsensitiveContains(needle) { return true }
        if event.provider.localizedCaseInsensitiveContains(needle) { return true }
        if event.channel.localizedCaseInsensitiveContains(needle) { return true }
        if event.computer.localizedCaseInsensitiveContains(needle) { return true }
        return false
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
