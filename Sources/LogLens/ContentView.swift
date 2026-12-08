import AppKit
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 188, ideal: 216, max: 280)
        } detail: {
            VStack(spacing: 0) {
                if let banner = model.banner {
                    BannerView(banner: banner) { model.banner = nil }
                }
                page
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolbar { toolbar }
        }
        .task {
            model.savedFilters.reload()
            SelfTest.runIfRequested()
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
            if ProcessInfo.processInfo.environment["APP_START_LIVE"] == "1" { model.startLive() }
            if let path = ProcessInfo.processInfo.environment["APP_IMPORT"], !path.isEmpty {
                model.importWindowsLog(URL(fileURLWithPath: path))
            }
            handlePendingFiles()
            model.startUpdateCheck()
        }
        .task(id: model.banner?.id) {
            guard let banner = model.banner, banner.kind == .info, banner.autoDismiss else { return }
            try? await Task.sleep(for: .seconds(8))
            if model.banner?.id == banner.id { model.banner = nil }
        }
        .onOpenURL { url in open(url) }
        .onReceive(NotificationCenter.default.publisher(for: .openLogFiles)) { note in
            guard let paths = note.object as? [String] else { return }
            for path in paths { open(URL(fileURLWithPath: path)) }
            AppDelegate.pendingFiles.removeAll()
        }
        .sheet(isPresented: Binding(
            get: { model.isHelpPresented },
            set: { model.isHelpPresented = $0 })) {
            HelpView()
                .environment(model)
                .themed()
        }
        .sheet(isPresented: Binding(
            get: { model.updates.isPresented },
            set: { model.updates.isPresented = $0 })) {
            UpdateSheet(updates: model.updates)
                .environment(model)
                .themed()
        }
    }

    private var sidebar: some View {
        List(selection: Binding(get: { model.sidebar }, set: { model.sidebar = $0 })) {
            Section("Monitor") {
                ForEach(SidebarItem.monitor) { row($0) }
            }
            Section("Problems") {
                ForEach(SidebarItem.problems) { item in
                    row(item, count: model.crashes.count)
                }
            }
            Section("Sources") {
                ForEach(SidebarItem.sources) { item in
                    row(item, count: item == .windows ? model.windowsEvents.count : nil)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("LogLens")
        .safeAreaInset(edge: .bottom) { sidebarFooter }
    }

    private var sidebarFooter: some View {
        HStack(spacing: Space.sm) {
            Button {
                model.isHelpPresented = true
            } label: {
                Label("Help", systemImage: "questionmark.circle")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Open LogLens Help")
            Spacer()
            Text("v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1")")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.sm)
    }

    private func row(_ item: SidebarItem, count: Int? = nil) -> some View {
        HStack(spacing: Space.sm) {
            Label(item.title, systemImage: item.symbol)
            Spacer(minLength: Space.xs)
            if let count, count > 0 {
                Text(count.formatted())
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Space.xs)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
            }
        }
        .tag(item)
        .help(item.title)
    }

    @ViewBuilder
    private var page: some View {
        switch model.sidebar ?? .overview {
        case .overview: OverviewView()
        case .live: LiveLogsView()
        case .history: HistoryView()
        case .crashes: CrashesView()
        case .windows: WindowsEventsView()
        case .saved: SavedFiltersView()
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                model.presentWindowsImportPanel()
            } label: {
                Label("Open Windows Log", systemImage: "square.and.arrow.down")
            }
            .help("Open a Windows Event Viewer log (Command-O)")

            Button {
                model.exportCurrentEvents()
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .help("Export the events on this page (Shift-Command-E)")
            .disabled(model.currentEvents.isEmpty)

            Button {
                model.advanced.toggle()
            } label: {
                Label("Advanced", systemImage: model.advanced ? "curlybraces.square.fill" : "curlybraces.square")
            }
            .help(model.advanced ? "Hide raw fields (Option-Command-A)" : "Show raw fields (Option-Command-A)")
        }
    }

    private func handlePendingFiles() {
        guard !AppDelegate.pendingFiles.isEmpty else { return }
        let paths = AppDelegate.pendingFiles
        AppDelegate.pendingFiles.removeAll()
        for path in paths { open(URL(fileURLWithPath: path)) }
    }

    private func open(_ url: URL) {
        if url.pathExtension.lowercased() == "logarchive" || url.hasDirectoryPath {
            model.openArchive(url)
        } else {
            model.importWindowsLog(url)
        }
    }
}
