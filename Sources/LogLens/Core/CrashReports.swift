import Foundation

/// A crash, hang, spin, panic, or other report from ~/Library/Logs/DiagnosticReports.
struct CrashReport: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    var url: URL
    var date: Date
    var appName: String
    var bundleID: String
    var version: String
    var osVersion: String
    var kind: String
    var exceptionType: String
    var termination: String
    var summary: String
    var frames: [String]
    var raw: String
    var isSystem: Bool

    var fileName: String { url.lastPathComponent }

    var plainExplanation: String {
        let kind = kind.lowercased()
        if kind.contains("panic") {
            return "The Mac restarted because macOS hit a problem it could not recover from. A kernel panic is usually caused by a device driver, a connected accessory, or failing hardware. Check for macOS updates and disconnect recent accessories."
        }
        if kind.contains("unresponsive") || kind.contains("hang") {
            return "An app stopped responding, so macOS sampled what it was doing. Force quitting the app is safe. If it repeats, update or remove the app."
        }
        if kind.contains("memory") {
            return "macOS shut the process down because the Mac ran low on memory. Quit apps you are not using, and check Activity Monitor for one app using a lot of memory."
        }
        if kind.contains("watchdog") {
            return "macOS restarted a process that stopped responding. This is often a temporary glitch; if it repeats, update the app or macOS."
        }
        if kind.contains("spin") {
            return "A process was working very hard for a long time. This is a performance report rather than a crash."
        }
        if kind.contains("retimer") {
            return "A display retimer reported a fault. This is the chip that drives the screen. If the display flickers, blacks out, or the Mac restarts, check for macOS updates and contact Apple Support."
        }
        if exceptionType.contains("EXC_BAD_ACCESS") {
            return "The app tried to read or write memory it does not own. This is a bug in the app or one of its plug-ins. Update the app; if it keeps happening, report the report file to its developer."
        }
        if exceptionType.contains("EXC_CRASH") || exceptionType.contains("SIGABRT") {
            return "The app was stopped after it detected an unrecoverable problem. Updating the app is the first fix; the stack below shows where it stopped."
        }
        if !termination.isEmpty {
            return "macOS ended the process: \(termination). This usually comes from the app itself or from a resource limit."
        }
        return "This is a diagnostic report macOS saved for the app. It may be a crash, a hang, or a fault. The raw report below has the full detail."
    }

    var dateText: String {
        Self.dateFormatter.string(from: date)
    }

    /// A readable report for support. The raw JSON stays in `raw`.
    var reportText: String {
        var lines = [
            "\(appName) — \(kind)",
            "Date: \(dateText)",
        ]
        if !bundleID.isEmpty { lines.append("Bundle: \(bundleID)") }
        if !version.isEmpty { lines.append("Version: \(version)") }
        if !osVersion.isEmpty { lines.append("System: \(osVersion)") }
        if !exceptionType.isEmpty { lines.append("Exception: \(exceptionType)") }
        if !termination.isEmpty { lines.append("Termination: \(termination)") }
        if !summary.isEmpty, summary != kind { lines.append("Summary: \(summary)") }
        if !frames.isEmpty {
            lines.append("")
            lines.append("Top frames:")
            lines.append(contentsOf: frames.map { "  \($0)" })
        }
        lines.append("")
        lines.append("Report: \(url.path)")
        return lines.joined(separator: "\n")
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d, yyyy 'at' HH:mm"
        return formatter
    }()
}

/// Reads crash reports off disk. File work happens off the main actor.
enum CrashReportLoader {
    static func load() async -> [CrashReport] {
        await Task.detached(priority: .userInitiated) {
            let home = FileManager.default.homeDirectoryForCurrentUser
            let folders: [(URL, Bool)] = [
                (home.appending(path: "Library/Logs/DiagnosticReports"), false),
                (URL(fileURLWithPath: "/Library/Logs/DiagnosticReports"), true),
            ]
            var reports: [CrashReport] = []
            var seen = Set<String>()
            for (folder, isSystem) in folders {
                guard let files = try? FileManager.default.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
                    options: [.skipsHiddenFiles]) else { continue }
                for url in files {
                    let ext = url.pathExtension.lowercased()
                    guard ["ips", "crash", "diag", "spin", "hang", "panic"].contains(ext) else { continue }
                    guard !seen.contains(url.lastPathComponent) else { continue }
                    if let report = parse(url: url, isSystem: isSystem) {
                        seen.insert(url.lastPathComponent)
                        reports.append(report)
                    }
                }
            }
            return reports.sorted { $0.date > $1.date }
        }.value
    }

    static func parse(url: URL, isSystem: Bool) -> CrashReport? {
        guard let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty else { return nil }
        if url.pathExtension.lowercased() == "ips" {
            return parseIPS(text: text, url: url, isSystem: isSystem)
        }
        return parseLegacy(text: text, url: url, isSystem: isSystem)
    }

    private static func parseIPS(text: String, url: URL, isSystem: Bool) -> CrashReport? {
        guard let newline = text.firstIndex(of: "\n") else { return nil }
        let headerText = String(text[..<newline])
        let bodyText = String(text[text.index(after: newline)...])
        guard let headerData = headerText.data(using: .utf8),
              let header = try? JSONSerialization.jsonObject(with: headerData) as? [String: Any]
        else { return nil }
        let body = (try? JSONSerialization.jsonObject(with: bodyText.data(using: .utf8) ?? Data())) as? [String: Any] ?? [:]

        let appName = LogParser.string(header["app_name"]).ifEmpty(LogParser.string(header["name"]))
        let timestamp = LogParser.string(header["timestamp"])
        let capture = LogParser.string(body["captureTime"])
        let date = LogDateParser.date(from: timestamp)
            ?? LogDateParser.date(from: capture)
            ?? (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            ?? .now

        let exception = body["exception"] as? [String: Any]
        let exceptionType = LogParser.string(exception?["type"])
        let terminationDict = body["termination"] as? [String: Any]
        let termination = terminationSummary(terminationDict)
        let kind = kindFor(url: url, bugType: LogParser.string(header["bug_type"]), exception: exceptionType)

        let frames = faultingFrames(body: body)
        let summary: String
        if !termination.isEmpty {
            summary = termination
        } else if !exceptionType.isEmpty {
            summary = exceptionType
        } else {
            summary = kind
        }

        return CrashReport(
            url: url,
            date: date,
            appName: appName.isEmpty ? friendlyName(for: url) : appName,
            bundleID: LogParser.string(header["bundleID"]),
            version: [LogParser.string(header["app_version"]), LogParser.string(header["build_version"])]
                .filter { !$0.isEmpty }.joined(separator: " "),
            osVersion: LogParser.string(header["os_version"]),
            kind: kind,
            exceptionType: exceptionType,
            termination: termination,
            summary: summary,
            frames: frames,
            raw: String(text.prefix(400_000)),
            isSystem: isSystem
        )
    }

    private static func terminationSummary(_ termination: [String: Any]?) -> String {
        guard let termination else { return "" }
        if let indicator = LogParser.value(termination["indicator"]) as? String, !indicator.isEmpty {
            return indicator
        }
        if let reason = LogParser.value(termination["reason"]) as? String, !reason.isEmpty {
            return reason
        }
        let namespace = LogParser.string(termination["namespace"])
        let code = LogParser.string(termination["code"])
        if !namespace.isEmpty || !code.isEmpty {
            return [namespace, code.isEmpty ? "" : "code \(code)"].filter { !$0.isEmpty }.joined(separator: " ")
        }
        return ""
    }

    private static func kindFor(url: URL, bugType: String, exception: String) -> String {
        let name = url.lastPathComponent.lowercased()
        if name.contains("panic") { return "Kernel panic" }
        if name.contains("retimercrash") { return "Display retimer" }
        if name.contains("excuserfault") { return "App unresponsive" }
        if name.contains("exccrash") { return "App crash" }
        if name.contains("jetsam") { return "Memory pressure" }
        if name.contains("watchdog") { return "Watchdog" }
        if name.contains("hang") { return "App hang" }
        if name.contains("spin") { return "Spin report" }
        if name.contains("shutdown") { return "Shutdown report" }
        if name.contains("wake") { return "Wake failure" }
        if exception.contains("EXC_BAD_ACCESS") { return "App crash" }
        if bugType == "309" { return "App fault" }
        if bugType == "298" { return "App crash" }
        return "Diagnostic report"
    }

    /// The first frames of the thread that stopped, resolved through usedImages.
    private static func faultingFrames(body: [String: Any], limit: Int = 12) -> [String] {
        guard let threads = body["threads"] as? [[String: Any]], !threads.isEmpty else { return [] }
        let index = min(max(LogParser.integer(body["faultingThread"]) ?? 0, 0), threads.count - 1)
        guard let frames = threads[index]["frames"] as? [[String: Any]] else { return [] }
        let images = body["usedImages"] as? [[String: Any]] ?? []
        return frames.prefix(limit).map { frame in
            let imageIndex = LogParser.integer(frame["imageIndex"]) ?? 0
            var image = ""
            if imageIndex >= 0, imageIndex < images.count {
                image = LogParser.string(images[imageIndex]["name"])
                if image.isEmpty {
                    let path = LogParser.string(images[imageIndex]["path"])
                    image = (path as NSString).lastPathComponent
                }
            }
            let symbol = LogParser.string(frame["symbol"])
            let offset = LogParser.integer(frame["imageOffset"]) ?? 0
            if !symbol.isEmpty {
                return "\(image.isEmpty ? "?" : image)  \(symbol)"
            }
            return "\(image.isEmpty ? "?" : image) + \(offset)"
        }
    }

    private static func parseLegacy(text: String, url: URL, isSystem: Bool) -> CrashReport? {
        var fields: [String: String] = [:]
        for line in text.split(separator: "\n").prefix(120) {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if !key.isEmpty, fields[key] == nil { fields[key] = value }
        }
        let date = LogDateParser.date(from: fields["Date/Time"] ?? "")
            ?? (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            ?? .now
        let exceptionType = fields["Exception Type"] ?? ""
        let termination = fields["Termination Reason"] ?? fields["Termination"] ?? ""
        let kind = kindFor(url: url, bugType: "", exception: exceptionType)
        return CrashReport(
            url: url,
            date: date,
            appName: fields["Process"] ?? friendlyName(for: url),
            bundleID: fields["Identifier"] ?? "",
            version: fields["Version"] ?? "",
            osVersion: fields["OS Version"] ?? "",
            kind: kind,
            exceptionType: exceptionType,
            termination: termination,
            summary: termination.isEmpty ? (exceptionType.isEmpty ? kind : exceptionType) : termination,
            frames: [],
            raw: String(text.prefix(400_000)),
            isSystem: isSystem
        )
    }
}

extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}

extension CrashReportLoader {
    /// Turns a report filename into a readable name: strips the date stamp and
    /// known prefixes such as ExcUserFault_ or Retired_.
    static func friendlyName(for url: URL) -> String {
        var name = url.deletingPathExtension().lastPathComponent
        if let range = name.range(of: #"[-_]\d{4}-\d{2}-\d{2}-\d{6}"#, options: .regularExpression) {
            name = String(name[..<range.lowerBound])
        }
        for prefix in ["ExcUserFault_", "ExcCrash_", "ExcResource_", "Retired_", "Diagnostic_"] {
            if name.hasPrefix(prefix) {
                name.removeFirst(prefix.count)
                break
            }
        }
        return name.isEmpty ? url.lastPathComponent : name
    }
}
