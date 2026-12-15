import AppKit
import SwiftUI

// LogLens
//   LogLens                      the app
//   APP_SNAPSHOT=<dir> LogLens   save a PNG of every page and Settings tab in light and dark mode, then quit
//   APP_SEED=1 LogLens           fill the pages with sample data (tools/snap.sh)
//   LogLens --selftest           run the self-test and quit with 0 or 1 (tools/selftest.sh)
//   APP_ACCENT=<id> LogLens      run with another accent from Theme.all (UI/Theme.swift)
//   APP_GRID=1 LogLens           draw the 8 pt grid and the layout probes over the window
//   EVTX_DUMP=<path> LogLens     use a different evtx_dump helper (development only)
//   APP_IMPORT=<file> LogLens    open a Windows log at launch (development only)
//   APP_START_LIVE=1 LogLens     start the live stream at launch (development only)
//   APP_NO_UPDATE_CHECK=1        skip the automatic GitHub update check (development only)
//   APP_VERSION_OVERRIDE=0.1.0   pretend to be another version for update testing (development only)
//   APP_UPDATE_AUTO_INSTALL=1    install a found update without clicking (development only)

@MainActor
final class ModelHolder: ObservableObject {
    let model = AppModel()
}

@main
struct LogLensApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var holder = ModelHolder()

    private var liveCommandTitle: String {
        if holder.model.isLive { return "Pause Live Log" }
        return holder.model.liveEvents.isEmpty ? "Start Live Log" : "Resume Live Log"
    }

    var body: some Scene {
        Window("LogLens", id: "main") {
            ContentView()
                .environment(holder.model)
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .frame(minWidth: 980, minHeight: 620)
        }
        .defaultSize(width: 1320, height: 820)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            ToolbarCommands()

            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { holder.model.checkForUpdates(manual: true) }
            }

            CommandGroup(replacing: .newItem) {
                Button("Open Windows Log…") { holder.model.presentWindowsImportPanel() }
                    .keyboardShortcut("o")
                Button("Open Log Archive…") { holder.model.presentOpenArchivePanel() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                Button("Open Text, XML or JSON…") { holder.model.presentDataOpenPanel() }
                    .keyboardShortcut("o", modifiers: [.command, .option])
                Button("Open HAR…") { holder.model.presentHAROpenPanel() }
                    .keyboardShortcut("h", modifiers: [.command, .option])
            }

            CommandGroup(after: .saveItem) {
                Button("Export Events…") { holder.model.exportCurrentEvents() }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                Button("Save Log Archive…") { holder.model.saveLogArchive() }
                    .keyboardShortcut("s", modifiers: [.command, .option])
            }

            CommandMenu("Logs") {
                Button(liveCommandTitle) { holder.model.toggleLive() }
                    .keyboardShortcut("r")
                Button("Reload History") { holder.model.loadHistory() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("Clear Live Log") { holder.model.clearLive() }
                    .keyboardShortcut("k")
                Divider()
                Button("Save Current Filter") { holder.model.saveCurrentFilter() }
                    .keyboardShortcut("d")
                Divider()
                Toggle("Advanced Mode", isOn: Binding(
                    get: { holder.model.advanced },
                    set: { holder.model.advanced = $0 }))
                    .keyboardShortcut("a", modifiers: [.command, .option])
                Divider()
                Button("Collect Diagnostics…") { holder.model.collectSysdiagnose() }
                    .disabled(holder.model.isCollectingDiagnostics)
            }

            CommandGroup(replacing: .help) {
                Button("LogLens Help") { holder.model.isHelpPresented = true }
                    .keyboardShortcut("?")
                Button("Copy Diagnostic Summary") { holder.model.copyDiagnosticSummary() }
                Divider()
                Button("Open Console") { holder.model.openConsole() }
                Button("Reveal Diagnostic Reports") { holder.model.reveal(AppPaths.userCrashReports) }
            }
        }

        Settings {
            SettingsView()
                .environment(holder.model)
                .themed()
        }
        .windowResizability(.contentSize)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Files that arrived before the window subscribed to the notification.
    static var pendingFiles: [String] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        AppDelegate.pendingFiles = filenames
        NotificationCenter.default.post(name: .openLogFiles, object: filenames)
        sender.reply(toOpenOrPrint: .success)
    }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}

extension Notification.Name {
    static let openLogFiles = Notification.Name("app.loglens.openLogFiles")
}
