import AppKit
import Foundation
import UniformTypeIdentifiers

/// Export, clipboard, file reveal, and system report actions.
extension AppModel {
    // MARK: Export and diagnostics

    var currentEvents: [LogEvent] {
        switch sidebar {
        case .live: filteredLive
        case .history: filteredHistory
        case .windows: filteredWindows
        default: []
        }
    }

    func exportCurrentEvents() {
        let events = currentEvents
        guard !events.isEmpty else {
            banner = Banner(message: "There are no events on this page to export.", kind: .error)
            return
        }
        let panel = NSSavePanel()
        panel.title = "Export Events"
        panel.nameFieldStringValue = "LogLens Events.csv"
        panel.allowedContentTypes = [.commaSeparatedText, .json, .plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text: String
        switch url.pathExtension.lowercased() {
        case "json": text = EventExporter.json(events)
        case "txt", "text", "log": text = EventExporter.text(events)
        default: text = EventExporter.csv(events)
        }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            banner = Banner(message: "Exported \(events.count.formatted()) events to \(url.lastPathComponent).", kind: .info)
        } catch {
            banner = Banner(message: "Could not export: \(error.localizedDescription)", kind: .error)
        }
    }

    func copy(_ event: LogEvent) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(EventExporter.report(event), forType: .string)
        banner = Banner(message: "Copied the event report.", kind: .info)
    }

    func copy(_ crash: CrashReport) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(crash.reportText, forType: .string)
        banner = Banner(message: "Copied the crash summary.", kind: .info)
    }

    func copyEventData(_ event: LogEvent) {
        guard !event.eventData.isEmpty else {
            banner = Banner(message: "This event has no EventData fields.", kind: .info)
            return
        }
        let text = event.eventData.map { "\($0.name): \($0.value)" }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        banner = Banner(message: "Copied the event data.", kind: .info)
    }

    func copyRaw(_ crash: CrashReport) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(crash.raw, forType: .string)
        banner = Banner(message: "Copied the raw crash report.", kind: .info)
    }

    /// Narrows History (or the Windows page) to the event's app/source.
    func focus(on event: LogEvent) {
        if event.origin == .windows {
            processFilter = event.provider.isEmpty ? event.process : event.provider
            searchText = ""
            subsystemFilter = ""
            customPredicate = ""
            sidebar = .windows
            return
        }
        processFilter = event.process
        searchText = ""
        subsystemFilter = ""
        customPredicate = ""
        scope = .problems
        range = .last15m
        historyArchive = nil
        sidebar = .history
        loadHistory()
    }

    func saveLogArchive() {
        let panel = NSSavePanel()
        panel.title = "Save a Log Archive"
        panel.nameFieldStringValue = "LogLens \(range.rawValue).logarchive"
        panel.allowedContentTypes = [UTType(filenameExtension: "logarchive") ?? .data]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        isCollectingDiagnostics = true
        Task { [weak self] in
            guard let self else { return }
            do {
                let saved = try await Diagnostics.saveLogArchive(range: self.range, to: url)
                self.banner = Banner(message: "Saved \(saved.lastPathComponent). Open it in History.", kind: .info)
            } catch {
                self.banner = Banner(message: "Could not save the log archive: \(error.localizedDescription)", kind: .error)
            }
            self.isCollectingDiagnostics = false
        }
    }

    func collectSysdiagnose() {
        guard !isCollectingDiagnostics else { return }
        isCollectingDiagnostics = true
        banner = Banner(message: "Collecting a diagnostic report. Approve the administrator prompt, then wait a few minutes…", kind: .info)
        Task { [weak self] in
            guard let self else { return }
            do {
                let path = try await Diagnostics.collectSysdiagnose()
                self.banner = Banner(message: "Diagnostic report ready: \(path)", kind: .info)
                Diagnostics.open(AppPaths.desktop)
            } catch {
                self.banner = Banner(message: "Diagnostic report failed: \(error.localizedDescription)", kind: .error)
            }
            self.isCollectingDiagnostics = false
        }
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openConsole() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Console.app"))
    }

}
