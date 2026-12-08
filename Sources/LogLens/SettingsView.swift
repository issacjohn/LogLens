import SwiftUI

/// The Settings window (Command-Comma). One tab per topic, each a grouped
/// Form sized to its content.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TabView(selection: Binding(
            get: { model.settingsTab },
            set: { model.settingsTab = $0 })) {
            ForEach(SettingsTab.allCases) { tab in
                page(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .noInitialFocus()
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings()
            case .appearance: AppearanceSettings()
            case .advanced: AdvancedSettings()
            }
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: 540)
    }
}

struct GeneralSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section("Live Logs") {
            Picker("Detail", selection: Binding(
                get: { model.scope },
                set: { model.scope = $0 })) {
                ForEach(LogScope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            }
            Text("Standard hides debug messages. “Problems only” keeps errors and faults.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section("History") {
            Picker("Default time range", selection: Binding(
                get: { model.range },
                set: { model.range = $0 })) {
                ForEach(DateRangePreset.allCases) { range in
                    Text(range.title).tag(range)
                }
            }
        }

        Section("Updates") {
            Toggle("Check for updates automatically", isOn: Binding(
                get: { model.updates.autoCheckEnabled },
                set: { model.updates.autoCheckEnabled = $0 }))
            Button("Check for Updates Now") { model.checkForUpdates(manual: true) }
            Text("LogLens checks the public GitHub release feed. No logs are sent.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section("About") {
            LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1")
            Text("LogLens reads the macOS unified log and Windows Event Viewer exports locally. The only network request is the optional update check against the public GitHub release feed; logs never leave this Mac.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct AdvancedSettings: View {
    @Environment(AppModel.self) private var model
    @StateObject private var parser = ParserStatus()

    var body: some View {
        Section("Event Details") {
            Toggle("Show raw fields and predicates", isOn: Binding(
                get: { model.advanced },
                set: { model.advanced = $0 }))
            Text("Advanced mode adds subsystem, category, process IDs, raw JSON, and a free-form NSPredicate field to the filter popover.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section("Windows Log Parser") {
            LabeledContent("evtx_dump") {
                Text(parser.version ?? "Checking…")
                    .foregroundStyle(parser.version == nil ? .secondary : .primary)
            }
            Text("Bundled Apache-2.0 parser from the evtx project. It converts .evtx records locally; nothing is sent anywhere.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if EVTXTool.executableURL == nil {
                Text("The helper is missing. Run ./build.sh again to reinstall LogLens.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }

        Section("Folders") {
            Button {
                model.reveal(AppPaths.applicationSupport)
            } label: {
                Label("Show Application Support", systemImage: "folder")
            }
            Button {
                model.reveal(AppPaths.userCrashReports)
            } label: {
                Label("Show Diagnostic Reports", systemImage: "folder")
            }
            Button {
                model.openConsole()
            } label: {
                Label("Open Console", systemImage: "terminal")
            }
        }
        .task {
            parser.version = await EVTXTool.version()
        }
    }

    /// Local state for the parser version, because @State is a SwiftUI macro
    /// whose plugin the Command Line Tools do not ship.
    final class ParserStatus: ObservableObject {
        @Published var version: String?
    }
}
