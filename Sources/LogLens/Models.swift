import Foundation

/// Where an event came from. macOS events are read from the unified log,
/// Windows events from an Event Viewer export the person opened.
enum EventOrigin: String, Codable, Sendable {
    case macOS, windows

    var title: String {
        switch self {
        case .macOS: "macOS"
        case .windows: "Windows"
        }
    }
}

/// One severity scale for both systems.
/// macOS has fault, error, default, info, debug. Windows has critical,
/// error, warning, information, verbose. Both map into these five.
enum LogLevel: String, Codable, CaseIterable, Identifiable, Sendable {
    case fault, error, warning, info, debug

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fault: "Fault"
        case .error: "Error"
        case .warning: "Warning"
        case .info: "Info"
        case .debug: "Debug"
        }
    }

    /// The name people know from Windows Event Viewer.
    var windowsTitle: String {
        switch self {
        case .fault: "Critical"
        case .error: "Error"
        case .warning: "Warning"
        case .info: "Information"
        case .debug: "Verbose"
        }
    }

    var symbol: String {
        switch self {
        case .fault: "exclamationmark.octagon.fill"
        case .error: "xmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .info: "info.circle.fill"
        case .debug: "ant.fill"
        }
    }

    /// Higher is more serious.
    var severity: Int {
        switch self {
        case .fault: 4
        case .error: 3
        case .warning: 2
        case .info: 1
        case .debug: 0
        }
    }

    var isProblem: Bool { self == .fault || self == .error }
}

/// One name/value pair from a Windows event's EventData block.
struct EventField: Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var value: String
}

/// A single line from the macOS unified log or from a Windows event log.
/// One type keeps the table, detail pane, search, and export simple.
struct LogEvent: Identifiable, Hashable, Sendable {
    var id = UUID()
    var date: Date
    var level: LogLevel = .info
    var process: String = ""
    var message: String = ""
    var origin: EventOrigin = .macOS
    /// True for macOS info-level and debug-level messages, which the
    /// "Standard" scope hides even though both use LogLevel.info.
    var isDetail = false

    // macOS
    var subsystem: String = ""
    var category: String = ""
    var processID: Int = 0
    var threadID: Int = 0
    var senderImage: String = ""
    var raw: String = ""

    // Windows
    var eventID: Int?
    var provider: String = ""
    var channel: String = ""
    var computer: String = ""
    var task: Int?
    var opcode: Int?
    var keywords: String = ""
    var recordID: Int?
    var user: String = ""
    var eventData: [EventField] = []

    /// What LogLens calls it in a list.
    var displayProcess: String {
        if origin == .windows, !provider.isEmpty { return provider }
        return process
    }

    /// A shorter source name for a table cell; Event Viewer calls it Source.
    var tableProcess: String {
        guard origin == .windows, !provider.isEmpty else { return process }
        let prefix = "Microsoft-Windows-"
        return provider.hasPrefix(prefix) ? String(provider.dropFirst(prefix.count)) : provider
    }

    var shortTime: String {
        Self.timeFormatter.string(from: date)
    }

    var fullTime: String {
        Self.fullFormatter.string(from: date)
    }

    /// The first useful line of a message, for a single-line table row.
    var headline: String {
        let cleaned = message
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned == "<private>" { return "Details hidden by macOS" }
        guard let newline = cleaned.firstIndex(of: "\n") else { return cleaned }
        let first = String(cleaned[..<newline]).trimmingCharacters(in: .whitespaces)
        let rest = String(cleaned[newline...]).trimmingCharacters(in: .whitespacesAndNewlines)
        if first.isEmpty && !rest.isEmpty { return rest }
        return first
    }

    /// The first line of the message, used as the detail pane's title.
    var titleText: String {
        headline.isEmpty ? "Event" : headline
    }

    /// Everything after the first line, when a message has more than one line.
    var bodyText: String {
        let cleaned = message
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let newline = cleaned.firstIndex(of: "\n") else { return "" }
        return String(cleaned[cleaned.index(after: newline)...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    private static let fullFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS Z"
        return formatter
    }()
}

/// How much of the log to pull into a history query.
enum DateRangePreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case last5m = "5m"
    case last15m = "15m"
    case lastHour = "1h"
    case last6h = "6h"
    case lastDay = "24h"
    case lastWeek = "7d"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .last5m: "Last 5 minutes"
        case .last15m: "Last 15 minutes"
        case .lastHour: "Last hour"
        case .last6h: "Last 6 hours"
        case .lastDay: "Last 24 hours"
        case .lastWeek: "Last 7 days"
        }
    }

    /// `log show --last` value.
    var logValue: String { rawValue }

    var seconds: TimeInterval {
        switch self {
        case .last5m: 300
        case .last15m: 900
        case .lastHour: 3_600
        case .last6h: 21_600
        case .lastDay: 86_400
        case .lastWeek: 604_800
        }
    }
}

/// Simple-mode severity choice. The raw predicate is built in LogQuery.
enum LogScope: String, Codable, CaseIterable, Identifiable, Sendable {
    case problems
    case standard
    case detailed
    case everything

    var id: String { rawValue }

    var title: String {
        switch self {
        case .problems: "Problems only"
        case .standard: "Standard"
        case .detailed: "Include details"
        case .everything: "Everything"
        }
    }

    var explanation: String {
        switch self {
        case .problems: "Errors and faults"
        case .standard: "Normal events, errors, and faults"
        case .detailed: "Also info-level messages"
        case .everything: "Also debug-level messages"
        }
    }

    var predicate: String? {
        self == .problems ? #"(messageType == "Error" OR messageType == "Fault")"# : nil
    }

    var includeInfo: Bool { self == .detailed || self == .everything }
    var includeDebug: Bool { self == .everything }
}

/// One channel (log name) in an imported Windows file, with its event count.
struct WindowsChannel: Identifiable, Hashable, Sendable {
    var name: String
    var count: Int
    var id: String { name }
}

/// A named search people can reuse. Stored as JSON in Application Support.
struct SavedFilter: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String = "New Filter"
    var text: String = ""
    var process: String = ""
    var subsystem: String = ""
    var scope: LogScope = .standard
    var range: DateRangePreset = .lastHour
    var createdAt = Date()

    var summary: String {
        var parts: [String] = []
        if !text.isEmpty { parts.append("“\(text)”") }
        if !process.isEmpty { parts.append("process \(process)") }
        if !subsystem.isEmpty { parts.append("subsystem \(subsystem)") }
        parts.append(scope.title)
        return parts.joined(separator: " · ")
    }
}

/// The sidebar pages.
enum SidebarItem: String, CaseIterable, Identifiable, Sendable {
    case overview, live, history, crashes, windows, data, har, saved

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .live: "Live Logs"
        case .history: "History"
        case .crashes: "Crashes"
        case .windows: "Windows Events"
        case .data: "Text, XML & JSON"
        case .har: "HAR"
        case .saved: "Saved Filters"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "gauge.medium"
        case .live: "dot.radiowaves.left.and.right"
        case .history: "clock.arrow.circlepath"
        case .crashes: "exclamationmark.triangle"
        case .windows: "desktopcomputer"
        case .data: "doc.text"
        case .har: "network"
        case .saved: "bookmark"
        }
    }

    static let monitor: [SidebarItem] = [.overview, .live, .history]
    static let problems: [SidebarItem] = [.crashes]
    static let sources: [SidebarItem] = [.windows, .data, .har, .saved]
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case general, appearance, advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .advanced: "Advanced"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .advanced: "wrench.and.screwdriver"
        }
    }
}
