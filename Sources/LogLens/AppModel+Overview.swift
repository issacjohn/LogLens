import AppKit
import Foundation

/// The Overview is a triage desk: scan once, group the noise, and hand people
/// a short list they can act on.
extension AppModel {
    private struct OverviewScan: Sendable {
        var problemCount: Int
        var faultCount: Int
        var errorCount: Int
        var topIssues: [IssueGroup]
    }

    func loadOverview(force: Bool = false) {
        guard !overview.isScanning else { return }
        guard force || !overview.hasScanned else { return }
        overview.isScanning = true
        let arguments = ["show", "--style", "ndjson", "--no-pager", "--last", "15m",
                         "--predicate", #"(messageType == "Error" OR messageType == "Fault")"#]
        Task { [weak self] in
            guard let self else { return }
            let result = try? await ProcessRunner.run(executable: "/usr/bin/log", arguments: arguments)
            let scan = await Task.detached(priority: .userInitiated) { () -> OverviewScan in
                let events = LogParser.events(fromJSONLines: result?.output ?? "")
                return OverviewScan(
                    problemCount: events.count,
                    faultCount: events.lazy.filter { $0.level == .fault }.count,
                    errorCount: events.lazy.filter { $0.level == .error }.count,
                    topIssues: IssueGrouper.groups(from: events, limit: 6))
            }.value
            self.overview.problemCount = scan.problemCount
            self.overview.faultCount = scan.faultCount
            self.overview.errorCount = scan.errorCount
            self.overview.topIssues = scan.topIssues
            self.overview.scannedAt = .now
            self.overview.isScanning = false
            self.overview.hasScanned = true
            if self.crashes.isEmpty { self.loadCrashes() }
        }
    }

    /// "View all problems" resets the log filters and shows the same 15-minute
    /// problems window the Overview scanned.
    func showOverviewProblems() {
        searchText = ""
        processFilter = ""
        subsystemFilter = ""
        customPredicate = ""
        scope = .problems
        range = .last15m
        historyArchive = nil
        sidebar = .history
        loadHistory()
    }

    /// Clicking a grouped issue narrows History to that app.
    func showIssue(_ issue: IssueGroup) {
        searchText = ""
        processFilter = issue.process == "Unknown" ? "" : issue.process
        subsystemFilter = ""
        customPredicate = ""
        scope = .problems
        range = .last15m
        historyArchive = nil
        sidebar = .history
        loadHistory()
    }

    var diagnosticSummary: String {
        let host = Host.current().localizedName ?? "This Mac"
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let os = "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        let scanned = overview.scannedAt?.formatted(date: .abbreviated, time: .shortened) ?? "not scanned yet"

        var lines = [
            "LogLens diagnostic summary",
            "Generated: \(Date.now.formatted(date: .abbreviated, time: .shortened))",
            "Mac: \(host) · \(os)",
            "Window: last \(overview.windowMinutes) minutes · scanned \(scanned)",
            "Problems: \(overview.problemCount.formatted()) (\(overview.faultCount.formatted()) faults, \(overview.errorCount.formatted()) errors)",
            "",
        ]

        if overview.topIssues.isEmpty {
            lines.append("Top issues: none.")
        } else {
            lines.append("Top issues:")
            for (index, issue) in overview.topIssues.enumerated() {
                lines.append("\(index + 1). \(issue.process) · \(issue.level.title) · \(issue.count.formatted()) events")
                lines.append("   \(issue.sample)")
                lines.append("   Last seen: \(issue.lastSeen.formatted(date: .abbreviated, time: .standard))")
            }
        }

        lines.append("")
        if crashes.isEmpty {
            lines.append("Recent crash reports: none.")
        } else {
            lines.append("Recent crash reports:")
            for crash in crashes.prefix(3) {
                lines.append("• \(crash.appName) · \(crash.kind) · \(crash.dateText)")
                if !crash.summary.isEmpty { lines.append("  \(crash.summary)") }
            }
        }

        lines.append("")
        lines.append("Open LogLens for full messages and stacks. No logs were uploaded.")
        return lines.joined(separator: "\n")
    }

    func copyIssue(_ issue: IssueGroup) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
            "\(issue.process) · \(issue.level.title) · \(issue.count) events\n\(issue.sample)",
            forType: .string)
        banner = Banner(message: "Copied the issue summary.", kind: .info)
    }

    func copyDiagnosticSummary() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(diagnosticSummary, forType: .string)
        banner = Banner(message: "Copied a diagnostic summary you can paste into a support request.", kind: .info)
    }
}
