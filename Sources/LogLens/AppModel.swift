import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

struct Banner: Identifiable, Hashable {
    enum Kind { case info, error }
    var id = UUID()
    var message: String
    var kind: Kind = .info
}

struct WindowsImportSummary: Hashable, Sendable {
    var fileName: String
    var format: String
    var date: Date
    var count: Int
    var truncated: Bool
}

/// Everything the window shows and everything the menus do.
@Observable
@MainActor
final class AppModel {
    // Navigation
    var sidebar: SidebarItem? = .overview
    var settingsTab: SettingsTab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "settings.tab") ?? "") ?? .general {
        didSet { if persistsDefaults { UserDefaults.standard.set(settingsTab.rawValue, forKey: "settings.tab") } }
    }

    // Filter state, shared by Live and History
    var searchText: String = ""
    var processFilter: String = ""
    var subsystemFilter: String = ""
    var customPredicate: String = ""
    var scope: LogScope {
        didSet { if persistsDefaults { UserDefaults.standard.set(scope.rawValue, forKey: "log.scope") } }
    }
    var range: DateRangePreset {
        didSet { if persistsDefaults { UserDefaults.standard.set(range.rawValue, forKey: "log.range") } }
    }
    var advanced: Bool {
        didSet { if persistsDefaults { UserDefaults.standard.set(advanced, forKey: "ui.advanced") } }
    }

    /// Snapshot and self-test runs must not change the real app's settings.
    private var persistsDefaults: Bool {
        ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil
    }

    // Events
    var liveEvents: [LogEvent] = []
    var historyEvents: [LogEvent] = []
    var windowsEvents: [LogEvent] = []
    var crashes: [CrashReport] = []
    var windowsImport: WindowsImportSummary?
    var windowsSourceURL: URL?

    // Selection
    var selectedLiveID: UUID?
    var selectedHistoryID: UUID?
    var selectedWindowsID: UUID?
    var selectedCrashID: String?
    var selectedSavedID: UUID?

    // Status
    var isLive = false
    var isHistoryLoading = false
    var historyProgress = 0
    var isCrashLoading = false
    var isImportingWindows = false
    var isCollectingDiagnostics = false
    var banner: Banner?
    var historyDuration: TimeInterval?
    var historyArchive: URL?
    var overview = OverviewState()
    var savedFilters = SavedFilterStore()

    private let maximumHistoryEvents = 50_000
    @ObservationIgnored private var streamer: LiveLogProcess?
    @ObservationIgnored private var liveFiltersTask: Task<Void, Never>?
    @ObservationIgnored private var historyLoader: HistoryLoader?
    @ObservationIgnored private var searchReloadTask: Task<Void, Never>?

    struct OverviewState {
        var isScanning = false
        var scannedAt: Date?
        var problemCount = 0
        var recentProblems: [LogEvent] = []
        var hasScanned = false
    }

    init() {
        let defaults = UserDefaults.standard
        scope = LogScope(rawValue: defaults.string(forKey: "log.scope") ?? "") ?? .problems
        range = DateRangePreset(rawValue: defaults.string(forKey: "log.range") ?? "") ?? .last5m
        advanced = defaults.bool(forKey: "ui.advanced")

        // Do not leave `log stream` or `log show` running after the app quits.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stopLive()
                self?.historyLoader?.cancel()
            }
        }
    }

    var query: LogQuery {
        LogQuery(text: searchText, process: processFilter, subsystem: subsystemFilter,
                 custom: customPredicate, scope: scope, range: range)
    }

    // MARK: Filtered lists

    var filteredLive: [LogEvent] {
        liveEvents.filter { scope.allows($0) && query.matchesLocally($0) }
    }

    var filteredHistory: [LogEvent] {
        historyEvents.filter { scope.allows($0) && query.matchesLocally($0) }
    }

    var filteredWindows: [LogEvent] {
        windowsEvents.filter { scope.allows($0) && query.matchesLocally($0) }
    }

    var filteredCrashes: [CrashReport] {
        guard !searchText.trimmed.isEmpty else { return crashes }
        let needle = searchText.trimmed
        return crashes.filter {
            [$0.appName, $0.summary, $0.kind, $0.bundleID, $0.exceptionType]
                .joined(separator: "\n").localizedCaseInsensitiveContains(needle)
        }
    }

    var selectedLiveEvent: LogEvent? { filteredLive.first { $0.id == selectedLiveID } }
    var selectedHistoryEvent: LogEvent? { filteredHistory.first { $0.id == selectedHistoryID } }
    var selectedWindowsEvent: LogEvent? { filteredWindows.first { $0.id == selectedWindowsID } }
    var selectedCrash: CrashReport? { crashes.first { $0.id == selectedCrashID } }
    var selectedSavedFilter: SavedFilter? { savedFilters.filters.first { $0.id == selectedSavedID } }

    var visibleEventCount: Int {
        switch sidebar {
        case .live: filteredLive.count
        case .history: filteredHistory.count
        case .windows: filteredWindows.count
        case .crashes: filteredCrashes.count
        default: 0
        }
    }

    // MARK: Live log

    func toggleLive() {
        isLive ? stopLive() : startLive()
    }

    func startLive() {
        if isLive { return }
        let streamer = streamer ?? LiveLogProcess(
            onEvents: { [weak self] events in
                Task { @MainActor in self?.appendLive(events) }
            },
            onExit: { [weak self] message in
                Task { @MainActor in self?.liveEnded(message: message) }
            })
        self.streamer = streamer
        do {
            try streamer.start(arguments: query.streamArguments())
            isLive = true
            sidebar = .live
            banner = nil
        } catch {
            banner = Banner(message: "Could not start the live log: \(error.localizedDescription)", kind: .error)
        }
    }

    func stopLive() {
        streamer?.stop()
        isLive = false
    }

    private func appendLive(_ events: [LogEvent]) {
        guard isLive else { return }
        // Newest first: stream arrives oldest to newest.
        liveEvents.insert(contentsOf: events.reversed(), at: 0)
        if liveEvents.count > 10_000 { liveEvents.removeLast(liveEvents.count - 10_000) }
    }

    private func liveEnded(message: String?) {
        guard isLive else { return }
        isLive = false
        if let message, !message.isEmpty {
            banner = Banner(message: message, kind: .error)
        }
    }

    /// Called when scope, process, or subsystem changes while streaming.
    func restartLiveIfNeeded() {
        guard isLive else { return }
        liveFiltersTask?.cancel()
        liveFiltersTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, !Task.isCancelled, self.isLive else { return }
            self.stopLive()
            self.startLive()
        }
    }

    func clearLive() {
        liveEvents.removeAll()
        selectedLiveID = nil
    }

    // MARK: History

    func loadHistory() {
        historyLoader?.cancel()
        isHistoryLoading = true
        historyProgress = 0
        banner = nil
        historyDuration = nil
        let arguments = query.historyArguments(archive: historyArchive)
        let loader = HistoryLoader(
            maxEvents: maximumHistoryEvents,
            onProgress: { [weak self] count in
                Task { @MainActor in self?.historyProgress = count }
            },
            onFinish: { [weak self] events, duration, truncated in
                Task { @MainActor in
                    guard let self else { return }
                    self.historyEvents = events
                    self.selectedHistoryID = events.first?.id
                    self.historyDuration = duration
                    self.isHistoryLoading = false
                    self.historyProgress = 0
                    self.historyLoader = nil
                    if truncated {
                        self.banner = Banner(
                            message: "Showing the most recent \(self.maximumHistoryEvents.formatted()) events. Narrow the time range to see older ones.",
                            kind: .info)
                    }
                }
            },
            onError: { [weak self] message in
                Task { @MainActor in
                    guard let self else { return }
                    self.banner = Banner(message: message, kind: .error)
                    self.isHistoryLoading = false
                    self.historyLoader = nil
                }
            })
        historyLoader = loader
        do {
            try loader.start(arguments: arguments)
        } catch {
            banner = Banner(message: error.localizedDescription, kind: .error)
            isHistoryLoading = false
            historyLoader = nil
        }
    }

    /// Typing in the History search reruns the query after a short pause, so
    /// results always match the text that is on screen.
    func scheduleHistoryReload() {
        searchReloadTask?.cancel()
        searchReloadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard let self, !Task.isCancelled else { return }
            self.loadHistory()
        }
    }

    func cancelHistory() {
        historyLoader?.cancel()
        historyLoader = nil
        isHistoryLoading = false
        historyProgress = 0
    }

    func openArchive(_ url: URL) {
        historyArchive = url
        sidebar = .history
        loadHistory()
    }

    func presentOpenArchivePanel() {
        let panel = NSOpenPanel()
        panel.title = "Open a Log Archive"
        panel.message = "Choose a .logarchive saved by Console, log collect, or LogLens."
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [UTType(filenameExtension: "logarchive") ?? .data, .data]
        if panel.runModal() == .OK, let url = panel.url {
            openArchive(url)
        }
    }

    /// Shows the recent errors the Overview found, in the History page.
    func showOverviewProblems() {
        guard !overview.recentProblems.isEmpty else {
            sidebar = .history
            loadHistory()
            return
        }
        historyEvents = overview.recentProblems
        historyArchive = nil
        historyDuration = nil
        sidebar = .history
        selectedHistoryID = overview.recentProblems.first?.id
    }

    func showOverviewProblem(_ event: LogEvent) {
        historyEvents = overview.recentProblems
        historyArchive = nil
        historyDuration = nil
        sidebar = .history
        selectedHistoryID = event.id
    }

    func closeArchive() {
        historyArchive = nil
        historyEvents = []
        selectedHistoryID = nil
        loadHistory()
    }

    // MARK: Crashes

    func loadCrashes() {
        guard !isCrashLoading else { return }
        isCrashLoading = true
        Task { [weak self] in
            let reports = await CrashReportLoader.load()
            guard let self else { return }
            self.crashes = reports
            if self.selectedCrashID == nil { self.selectedCrashID = reports.first?.id }
            self.isCrashLoading = false
        }
    }

    // MARK: Windows events

    func presentWindowsImportPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open a Windows Event Viewer Log"
        panel.message = "Choose a .evtx file or an Event Viewer XML, CSV, or JSON export."
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.data, .xml, .commaSeparatedText, .json]
        if panel.runModal() == .OK, let url = panel.url {
            importWindowsLog(url)
        }
    }

    func importWindowsLog(_ url: URL) {
        guard !isImportingWindows else { return }
        isImportingWindows = true
        banner = Banner(message: "Reading \(url.lastPathComponent)…", kind: .info)
        sidebar = .windows
        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await WindowsLogImporter.load(url: url)
                self.windowsEvents = result.events
                self.searchText = ""
                self.processFilter = ""
                self.subsystemFilter = ""
                if self.scope == .problems, !result.events.contains(where: { $0.level.isProblem }) {
                    self.scope = .standard
                }
                self.windowsSourceURL = url
                self.windowsImport = WindowsImportSummary(
                    fileName: url.lastPathComponent, format: result.format, date: .now,
                    count: result.events.count, truncated: result.truncated)
                self.selectedWindowsID = result.events.first?.id
                self.isImportingWindows = false
                NSLog("LogLens: imported %d %@ events from %@",
                      result.events.count, result.format, url.lastPathComponent)
                self.banner = result.truncated
                    ? Banner(message: "Loaded the first \(WindowsLogImporter.maximumEvents.formatted()) events from \(url.lastPathComponent).", kind: .info)
                    : Banner(message: "Loaded \(result.events.count.formatted()) events from \(url.lastPathComponent).", kind: .info)
            } catch {
                self.isImportingWindows = false
                self.banner = Banner(message: error.localizedDescription, kind: .error)
                NSLog("LogLens: could not import %@: %@", url.lastPathComponent, error.localizedDescription)
            }
        }
    }

    func closeWindowsImport() {
        windowsEvents = []
        windowsImport = nil
        windowsSourceURL = nil
        selectedWindowsID = nil
    }

    // MARK: Saved filters

    func saveCurrentFilter() {
        var name = searchText.trimmed
        if name.isEmpty { name = processFilter.trimmed }
        if name.isEmpty { name = subsystemFilter.trimmed }
        if name.isEmpty { name = "\(scope.title) · \(range.title)" }
        savedFilters.add(SavedFilter(name: name, text: searchText, process: processFilter,
                                     subsystem: subsystemFilter, scope: scope, range: range))
        banner = Banner(message: "Saved “\(name)” in Saved Filters.", kind: .info)
    }

    func applySavedFilter(_ filter: SavedFilter) {
        searchText = filter.text
        processFilter = filter.process
        subsystemFilter = filter.subsystem
        scope = filter.scope
        range = filter.range
        historyArchive = nil
        sidebar = .history
        loadHistory()
    }

    // MARK: Overview

    func loadOverview(force: Bool = false) {
        guard !overview.isScanning else { return }
        guard force || !overview.hasScanned else { return }
        overview.isScanning = true
        let arguments = ["show", "--style", "ndjson", "--no-pager", "--last", "15m",
                         "--predicate", #"(messageType == "Error" OR messageType == "Fault")"#]
        Task { [weak self] in
            guard let self else { return }
            let result = try? await ProcessRunner.run(executable: "/usr/bin/log", arguments: arguments)
            let events = await Task.detached(priority: .userInitiated) {
                LogParser.events(fromJSONLines: result?.output ?? "")
            }.value
            self.overview.problemCount = events.count
            let sorted = events.sorted { $0.date > $1.date }
            var recent: [LogEvent] = []
            var seenProcesses = Set<String>()
            for event in sorted where seenProcesses.insert(event.process).inserted {
                recent.append(event)
                if recent.count == 5 { break }
            }
            if recent.count < 5 {
                var seenMessages = Set(recent.map { $0.process + "|" + $0.headline })
                for event in sorted where !seenProcesses.contains(event.process) {
                    if seenMessages.insert(event.process + "|" + event.headline).inserted {
                        recent.append(event)
                        if recent.count == 5 { break }
                    }
                }
            }
            self.overview.recentProblems = recent
            self.overview.scannedAt = .now
            self.overview.isScanning = false
            self.overview.hasScanned = true
            if self.crashes.isEmpty { self.loadCrashes() }
        }
    }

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
        NSPasteboard.general.setString(crash.raw, forType: .string)
        banner = Banner(message: "Copied the crash report.", kind: .info)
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

    // MARK: Snapshots

    /// Fills every page with realistic data so snapshots show the real layout.
    func seedForSnapshots() {
        let now = Date()
        liveEvents = DemoData.liveEvents(now: now)
        historyEvents = DemoData.historyEvents(now: now)
        windowsEvents = DemoData.windowsEvents(now: now)
        windowsImport = WindowsImportSummary(fileName: "Security.evtx", format: "EVTX", date: now,
                                             count: windowsEvents.count, truncated: false)
        scope = .standard
        savedFilters.seedForSnapshots()
        selectedLiveID = liveEvents.first?.id
        selectedHistoryID = historyEvents.first?.id
        selectedWindowsID = windowsEvents.first?.id
        selectedSavedID = savedFilters.filters.first?.id
        overview.problemCount = 18
        overview.scannedAt = now
        overview.recentProblems = liveEvents.filter(\.level.isProblem).prefix(5).map { $0 }
        overview.hasScanned = true
        crashes = DemoData.crashes(now: now)
        selectedCrashID = crashes.first?.id
    }

    func prepareSnapshot(page: SidebarItem) {
        switch page {
        case .live: selectedLiveID = liveEvents.first?.id
        case .history: selectedHistoryID = historyEvents.first?.id
        case .windows: selectedWindowsID = windowsEvents.first?.id
        case .crashes: selectedCrashID = crashes.first?.id
        case .saved: selectedSavedID = savedFilters.filters.first?.id
        case .overview: break
        }
    }
}

extension LogScope {
    /// Client-side check used for lists already in memory.
    func allows(_ event: LogEvent) -> Bool {
        switch self {
        case .problems: event.level.isProblem
        case .standard: !event.isDetail
        case .detailed: event.level != .debug
        case .everything: true
        }
    }
}
