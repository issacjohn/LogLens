import Foundation
import Observation

enum AppPaths {
    static var applicationSupport: URL {
        let url = URL.applicationSupportDirectory.appending(path: "LogLens", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var filtersFile: URL { applicationSupport.appending(path: "filters.json") }

    static var userCrashReports: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/DiagnosticReports")
    }

    static var systemCrashReports: URL { URL(fileURLWithPath: "/Library/Logs/DiagnosticReports") }

    static var desktop: URL { FileManager.default.homeDirectoryForCurrentUser.appending(path: "Desktop") }
}

/// Saved searches, persisted as JSON. Small enough that a database would be
/// more moving parts than it is worth.
@Observable
@MainActor
final class SavedFilterStore {
    private(set) var filters: [SavedFilter] = []

    init() { reload() }

    func reload() {
        guard let data = try? Data(contentsOf: AppPaths.filtersFile),
              let decoded = try? JSONDecoder().decode([SavedFilter].self, from: data)
        else {
            filters = []
            return
        }
        filters = decoded.sorted { $0.createdAt < $1.createdAt }
    }

    func add(_ filter: SavedFilter) {
        var filter = filter
        if filter.name.trimmed.isEmpty { filter.name = "Untitled Filter" }
        filters.append(filter)
        save()
    }

    func update(_ filter: SavedFilter) {
        if let index = filters.firstIndex(where: { $0.id == filter.id }) {
            filters[index] = filter
            save()
        }
    }

    func remove(id: UUID) {
        filters.removeAll { $0.id == id }
        save()
    }

    func remove(at offsets: IndexSet) {
        filters.remove(atOffsets: offsets)
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(filters) {
            try? data.write(to: AppPaths.filtersFile, options: .atomic)
        }
    }

    /// Snapshots show three realistic saved searches.
    func seedForSnapshots() {
        guard filters.isEmpty else { return }
        filters = [
            SavedFilter(name: "Wi‑Fi problems", text: "wifi", scope: .problems, range: .lastDay),
            SavedFilter(name: "App crashes", text: "crash", scope: .problems, range: .lastWeek),
            SavedFilter(name: "Bluetooth", process: "bluetoothd", scope: .standard, range: .lastHour),
        ]
    }
}

/// Converts events to text people can paste, mail, or open in a spreadsheet.
enum EventExporter {
    static func csv(_ events: [LogEvent]) -> String {
        let header = ["time", "level", "origin", "process", "event_id", "subsystem", "category",
                      "channel", "computer", "user", "message"]
        var lines = [header.map(escapeCSV).joined(separator: ",")]
        for event in events {
            let row = [
                event.fullTime,
                event.origin == .windows ? event.level.windowsTitle : event.level.title,
                event.origin.title,
                event.displayProcess,
                event.eventID.map(String.init) ?? "",
                event.subsystem,
                event.category,
                event.channel,
                event.computer,
                event.user,
                event.message,
            ]
            lines.append(row.map(escapeCSV).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func json(_ events: [LogEvent]) -> String {
        let objects: [[String: Any]] = events.map { event in
            var object: [String: Any] = [
                "time": ISO8601DateFormatter().string(from: event.date),
                "level": event.level.rawValue,
                "origin": event.origin.rawValue,
                "process": event.displayProcess,
                "message": event.message,
            ]
            if !event.subsystem.isEmpty { object["subsystem"] = event.subsystem }
            if !event.category.isEmpty { object["category"] = event.category }
            if event.processID != 0 { object["process_id"] = event.processID }
            if event.threadID != 0 { object["thread_id"] = event.threadID }
            if let eventID = event.eventID { object["event_id"] = eventID }
            if !event.provider.isEmpty { object["provider"] = event.provider }
            if !event.channel.isEmpty { object["channel"] = event.channel }
            if !event.computer.isEmpty { object["computer"] = event.computer }
            if !event.user.isEmpty { object["user"] = event.user }
            if !event.eventData.isEmpty {
                object["event_data"] = Dictionary(uniqueKeysWithValues: event.eventData.map { ($0.name, $0.value) })
            }
            return object
        }
        guard let data = try? JSONSerialization.data(withJSONObject: objects,
                                                     options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8)
        else { return "[]" }
        return text + "\n"
    }

    static func text(_ events: [LogEvent]) -> String {
        events.map(report).joined(separator: "\n\n" + String(repeating: "─", count: 60) + "\n\n")
    }

    static func report(_ event: LogEvent) -> String {
        var lines = [
            "Time:      \(event.fullTime)",
            "Level:     \(event.origin == .windows ? event.level.windowsTitle : event.level.title)",
            "Source:    \(event.origin.title)",
            "Process:   \(event.displayProcess)",
        ]
        if let eventID = event.eventID { lines.append("Event ID:  \(eventID)") }
        if !event.subsystem.isEmpty { lines.append("Subsystem: \(event.subsystem)") }
        if !event.category.isEmpty { lines.append("Category:  \(event.category)") }
        if !event.channel.isEmpty { lines.append("Channel:   \(event.channel)") }
        if !event.computer.isEmpty { lines.append("Computer:  \(event.computer)") }
        if !event.user.isEmpty { lines.append("User:      \(event.user)") }
        if event.processID != 0 { lines.append("PID:       \(event.processID)") }
        if event.threadID != 0 { lines.append("Thread:    \(event.threadID)") }
        if !event.senderImage.isEmpty { lines.append("Library:   \(event.senderImage)") }
        lines.append("")
        lines.append("Message:")
        lines.append(event.message)
        if !event.eventData.isEmpty {
            lines.append("")
            lines.append("Event data:")
            lines.append(contentsOf: event.eventData.map { "  \($0.name): \($0.value)" })
        }
        return lines.joined(separator: "\n")
    }

    private static func escapeCSV(_ value: String) -> String {
        let needsQuotes = value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r")
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return needsQuotes ? "\"\(escaped)\"" : escaped
    }
}

/// System report helpers. `log collect` needs no password; sysdiagnose does.
enum Diagnostics {
    static func saveLogArchive(range: DateRangePreset, to url: URL) async throws -> URL {
        let result = try await ProcessRunner.run(
            executable: "/usr/bin/log",
            arguments: ["collect", "--last", range.logValue, "--output", url.path])
        guard result.succeeded || FileManager.default.fileExists(atPath: url.path) else {
            throw ProcessRunnerError.launchFailed(result.error.trimmed.isEmpty ? "log collect failed" : result.error)
        }
        return url
    }

    /// Runs sysdiagnose with the standard macOS administrator prompt. The
    /// bundle takes several minutes and appears on the Desktop.
    static func collectSysdiagnose() async throws -> String {
        let directory = AppPaths.desktop.path
        let command = "/usr/bin/sysdiagnose -f \(shellQuoted(directory))"
        let script = "do shell script \"\(command.replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"
        let result = try await ProcessRunner.run(executable: "/usr/bin/osascript", arguments: ["-e", script])
        guard result.succeeded else {
            throw ProcessRunnerError.launchFailed(result.error.trimmed.isEmpty
                ? "sysdiagnose was cancelled or failed"
                : result.error.trimmed)
        }
        return result.output.trimmed.isEmpty ? directory : result.output.trimmed
    }

    static func open(_ url: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = [url.path]
        try? process.run()
    }

    private static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
