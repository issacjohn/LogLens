import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

struct Banner: Identifiable {
    enum Kind { case info, error }
    var id = UUID()
    var message: String
    var kind: Kind = .info
    var actionTitle: String?
    var action: (() -> Void)?
    /// Update banners stay until the person acts or dismisses them.
    var autoDismiss = true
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
    var windowsLevels: Set<LogLevel> = Set(LogLevel.allCases) {
        didSet { resetWindowsView() }
    }
    var windowsLevelCounts: [LogLevel: Int] = [:]
    var windowsChannel = "" {
        didSet { resetWindowsView() }
    }
    var windowsChannels: [WindowsChannel] = []
    var windowsVisibleLimit = 2_000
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
    var isHelpPresented = false
    let updates = UpdateController()
    let dataViewer = DataViewerModel()
    let harViewer = HARViewerModel()

    private let maximumHistoryEvents = 50_000
    @ObservationIgnored private var streamer: LiveLogProcess?
    @ObservationIgnored private var liveFiltersTask: Task<Void, Never>?
    @ObservationIgnored private var historyLoader: HistoryLoader?
    @ObservationIgnored private var windowsFilterCache: (key: WindowsFilterKey, events: [LogEvent])?
    @ObservationIgnored private var historyFilterCache: (key: HistoryFilterKey, events: [LogEvent])?
    @ObservationIgnored private var liveFilterCache: (key: LiveFilterKey, events: [LogEvent])?

    private struct WindowsFilterKey: Equatable {
        var levels: Set<LogLevel>
        var channel: String
        var text: String
        var process: String
        var subsystem: String
        var count: Int
        var importedAt: Date?
    }

    private struct HistoryFilterKey: Equatable {
        var text: String
        var process: String
        var subsystem: String
        var scope: LogScope
    }

    private struct LiveFilterKey: Equatable {
        var text: String
        var process: String
        var subsystem: String
        var scope: LogScope
    }

    struct OverviewState {
        var isScanning = false
        var scannedAt: Date?
        var problemCount = 0
        var faultCount = 0
        var errorCount = 0
        var topIssues: [IssueGroup] = []
        var hasScanned = false
        let windowMinutes = 15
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
        let key = LiveFilterKey(text: searchText, process: processFilter,
                                subsystem: subsystemFilter, scope: scope)
        if let cache = liveFilterCache, cache.key == key { return cache.events }
        let result = liveEvents.filter { scope.allows($0) && query.matchesLocally($0) }
        liveFilterCache = (key, result)
        return result
    }

    var filteredHistory: [LogEvent] {
        let key = HistoryFilterKey(text: searchText, process: processFilter,
                                   subsystem: subsystemFilter, scope: scope)
        if let cache = historyFilterCache, cache.key == key { return cache.events }
        let result = historyEvents.filter { scope.allows($0) && query.matchesLocally($0) }
        historyFilterCache = (key, result)
        return result
    }

    var filteredWindows: [LogEvent] {
        let key = WindowsFilterKey(levels: windowsLevels, channel: windowsChannel,
                                   text: searchText, process: processFilter,
                                   subsystem: subsystemFilter, count: windowsEvents.count,
                                   importedAt: windowsImport?.date)
        if let cache = windowsFilterCache, cache.key == key { return cache.events }
        let result = windowsEvents.filter {
            windowsLevels.contains($0.level)
                && (windowsChannel.isEmpty || $0.channel == windowsChannel)
                && query.matchesLocally($0)
        }
        windowsFilterCache = (key, result)
        return result
    }

    /// The table renders this prefix. Switching level chips is instant even
    /// when the log holds 35,000 events; Show More adds another page.
    var windowsVisibleEvents: [LogEvent] {
        Array(filteredWindows.prefix(windowsVisibleLimit))
    }

    func showMoreWindows() {
        windowsVisibleLimit += 5_000
    }

    /// Filters changed: show the first page again and keep the selection on a
    /// row that is actually in the table.
    func resetWindowsView() {
        windowsVisibleLimit = 2_000
        let visible = Array(filteredWindows.prefix(windowsVisibleLimit))
        if !visible.contains(where: { $0.id == selectedWindowsID }) {
            selectedWindowsID = visible.first?.id
        }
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
        liveFilterCache = nil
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
        liveFilterCache = nil
        selectedLiveID = nil
    }

    // MARK: History

    func loadHistory() {
        historyLoader?.cancel()
        isHistoryLoading = true
        historyProgress = 0
        banner = nil
        historyDuration = nil
        // Text is filtered locally so typing never waits on `log show`.
        let arguments = query.historyArguments(archive: historyArchive, includingText: false)
        let loader = HistoryLoader(
            maxEvents: maximumHistoryEvents,
            onProgress: { [weak self] count in
                Task { @MainActor in self?.historyProgress = count }
            },
            onFinish: { [weak self] events, duration, truncated in
                Task { @MainActor in
                    guard let self else { return }
                    self.historyEvents = events
                    self.historyFilterCache = nil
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

    func cancelHistory() {
        historyLoader?.cancel()
        historyLoader = nil
        isHistoryLoading = false
        historyProgress = 0
    }

    func openHARFile(_ url: URL) {
        harViewer.load(url)
        sidebar = .har
    }

    func presentHAROpenPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open a HAR File"
        panel.message = "Choose a HAR exported from a browser's Network panel."
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "har") ?? .json, .json, .data]
        if panel.runModal() == .OK, let url = panel.url {
            openHARFile(url)
        }
    }

    func openDataFile(_ url: URL) {
        dataViewer.load(url)
        sidebar = .data
    }

    func presentDataOpenPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open Text, XML, or JSON"
        panel.message = "LogLens pretty-prints JSON and XML and shows text and log files line for line."
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.json, .xml, .plainText, .log, .data]
        if panel.runModal() == .OK, let url = panel.url {
            openDataFile(url)
        }
    }

    /// Finds the right home for a file opened from Finder: archive, HAR,
    /// Windows event log, or the text/XML/JSON viewer.
    func openFile(_ url: URL) {
        let destination = FileRouter.destination(for: url)
        NSLog("LogLens: opening %@ in %@", url.lastPathComponent, destination.title)
        switch destination {
        case .archive: openArchive(url)
        case .har: openHARFile(url)
        case .windows: importWindowsLog(url)
        case .data: openDataFile(url)
        }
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

    func closeArchive() {
        historyArchive = nil
        historyEvents = []
        historyFilterCache = nil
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
                self.selectedWindowsID = nil
                self.windowsEvents = result.events
                self.windowsLevelCounts = Dictionary(grouping: result.events, by: \.level).mapValues(\.count)
                self.windowsChannels = Dictionary(grouping: result.events, by: \.channel)
                    .map { WindowsChannel(name: $0.key, count: $0.value.count) }
                    .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
                self.windowsChannel = ""
                self.searchText = ""
                self.processFilter = ""
                self.subsystemFilter = ""
                let problems = result.events.lazy.filter { $0.level.isProblem }.count
                if problems > 0, problems * 20 >= result.events.count {
                    self.windowsLevels = [.fault, .error, .warning]
                } else {
                    self.windowsLevels = Set(LogLevel.allCases)
                }
                self.windowsSourceURL = url
                self.windowsImport = WindowsImportSummary(
                    fileName: url.lastPathComponent, format: result.format, date: .now,
                    count: result.events.count, truncated: result.truncated)
                self.isImportingWindows = false
                NSLog("LogLens: imported %d %@ events from %@",
                      result.events.count, result.format, url.lastPathComponent)
                let allLevels = self.windowsLevels == Set(LogLevel.allCases)
                let levelNote = allLevels ? "" : " Showing errors and warnings first."
                let message = result.truncated
                    ? "Loaded the first \(WindowsLogImporter.maximumEvents.formatted()) events from \(url.lastPathComponent).\(levelNote)"
                    : "Loaded \(result.events.count.formatted()) events from \(url.lastPathComponent).\(levelNote)"
                self.banner = Banner(
                    message: message,
                    kind: .info,
                    actionTitle: allLevels ? nil : "Show All",
                    action: allLevels ? nil : { [weak self] in
                        self?.windowsLevels = Set(LogLevel.allCases)
                    })
                // Let the table finish its first reload before changing selection.
                try? await Task.sleep(for: .milliseconds(350))
                let visible = result.events.filter { self.windowsLevels.contains($0.level) }
                self.selectedWindowsID = visible.first?.id ?? result.events.first?.id
            } catch {
                self.isImportingWindows = false
                self.banner = Banner(message: error.localizedDescription, kind: .error)
                NSLog("LogLens: could not import %@: %@", url.lastPathComponent, error.localizedDescription)
            }
        }
    }

    func closeWindowsImport() {
        windowsEvents = []
        windowsLevels = Set(LogLevel.allCases)
        windowsLevelCounts = [:]
        windowsChannel = ""
        windowsChannels = []
        windowsImport = nil
        windowsSourceURL = nil
        selectedWindowsID = nil
    }

    // MARK: Saved filters

    var lastDeletedFilter: SavedFilter?

    func deleteSavedFilter(_ filter: SavedFilter) {
        lastDeletedFilter = filter
        savedFilters.remove(id: filter.id)
        if selectedSavedID == filter.id {
            selectedSavedID = savedFilters.filters.first?.id
        }
        banner = Banner(message: "Deleted “\(filter.name)”.", kind: .info, actionTitle: "Undo") { [weak self] in
            self?.undoDeleteSavedFilter()
        }
    }

    func undoDeleteSavedFilter() {
        guard let filter = lastDeletedFilter else { return }
        savedFilters.add(filter)
        selectedSavedID = filter.id
        lastDeletedFilter = nil
        banner = Banner(message: "Restored “\(filter.name)”.", kind: .info)
    }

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

    // MARK: Updates

    func checkForUpdates(manual: Bool) {
        Task { [weak self] in
            guard let self else { return }
            let info = await updates.check(manual: manual)
            if let info {
                NSLog("LogLens: update available %@", info.version)
                if ProcessInfo.processInfo.environment["APP_UPDATE_AUTO_INSTALL"] == "1" {
                    await updates.install(info)
                    return
                }
                if !manual {
                    banner = Banner(message: "LogLens \(info.version) is available.",
                                    kind: .info, actionTitle: "Update",
                                    action: { [weak self] in
                                        self?.updates.isPresented = true
                                    },
                                    autoDismiss: false)
                }
            }
        }
    }

    /// Called once when the window appears. Snapshot and self-test runs never
    /// touch the network.
    func startUpdateCheck() {
        let environment = ProcessInfo.processInfo.environment
        guard environment["APP_SNAPSHOT"] == nil,
              environment["APP_NO_UPDATE_CHECK"] == nil,
              !SelfTest.requested else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self else { return }
            guard let info = await updates.checkAutomatically() else { return }
            NSLog("LogLens: update available %@", info.version)
            if ProcessInfo.processInfo.environment["APP_UPDATE_AUTO_INSTALL"] == "1" {
                await updates.install(info)
                return
            }
            banner = Banner(message: "LogLens \(info.version) is available.",
                            kind: .info, actionTitle: "Update",
                            action: { [weak self] in
                                self?.updates.isPresented = true
                            },
                            autoDismiss: false)
        }
    }

    // MARK: Overview

    // MARK: Snapshots

    /// Fills every page with realistic data so snapshots show the real layout.
    func seedForSnapshots() {
        let now = Date()
        liveEvents = DemoData.liveEvents(now: now)
        historyEvents = DemoData.historyEvents(now: now)
        windowsEvents = DemoData.windowsEvents(now: now)
        windowsImport = WindowsImportSummary(fileName: "Security.evtx", format: "EVTX", date: now,
                                             count: windowsEvents.count, truncated: false)
        windowsLevelCounts = Dictionary(grouping: windowsEvents, by: \.level).mapValues(\.count)
        windowsChannels = Dictionary(grouping: windowsEvents, by: \.channel)
            .map { WindowsChannel(name: $0.key, count: $0.value.count) }
            .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
        windowsLevels = Set(LogLevel.allCases)
        windowsChannel = ""
        scope = .standard
        savedFilters.seedForSnapshots()
        selectedLiveID = liveEvents.first?.id
        selectedHistoryID = historyEvents.first?.id
        selectedWindowsID = windowsEvents.first?.id
        selectedSavedID = savedFilters.filters.first?.id
        let baseProblems = (liveEvents + historyEvents).filter(\.level.isProblem)
        var demoProblems: [LogEvent] = []
        for copyIndex in 0..<3 {
            for event in baseProblems {
                var copy = event
                copy.id = UUID()
                copy.date = event.date.addingTimeInterval(Double(-copyIndex) * 240)
                demoProblems.append(copy)
            }
        }
        overview.problemCount = demoProblems.count
        overview.faultCount = demoProblems.filter { $0.level == .fault }.count
        overview.errorCount = demoProblems.filter { $0.level == .error }.count
        overview.topIssues = IssueGrouper.groups(from: demoProblems, limit: 6)
        overview.scannedAt = now
        overview.hasScanned = true
        crashes = DemoData.crashes(now: now)
        selectedCrashID = crashes.first?.id
        dataViewer.loadSample()
        harViewer.loadSample()
    }

    func prepareSnapshot(page: SidebarItem) {
        // The History shot shows the removable filter chips.
        processFilter = page == .history ? "Safari" : ""
        switch page {
        case .live: selectedLiveID = liveEvents.first?.id
        case .history: selectedHistoryID = historyEvents.first?.id
        case .windows: selectedWindowsID = windowsEvents.first?.id
        case .crashes: selectedCrashID = crashes.first?.id
        case .saved: selectedSavedID = savedFilters.filters.first?.id
        case .data: break
        case .har: break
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
