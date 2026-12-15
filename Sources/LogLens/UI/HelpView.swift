import SwiftUI

/// A short, friendly help sheet. It teaches the three workflows and the
/// shortcuts without turning into a manual.
struct HelpView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    startHere
                    scopes
                    shortcuts
                    windowsLogs
                    dataViewer
                    harViewer
                    privacy
                }
                .padding(Space.xl)
            }
            Divider()
            footer
        }
        .frame(width: 640, height: 680)
        .background(.background)
        .noInitialFocus()
    }

    private var header: some View {
        HStack(spacing: Space.md) {
            AppLogo(size: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text("LogLens Help")
                    .font(.title2.weight(.semibold))
                Text("A calm place to find out what went wrong.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1")")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(Space.lg)
    }

    private var startHere: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            SectionLabel(text: "Start here")
            HelpStep(number: "1", symbol: "gauge.medium",
                     title: "Look at Top issues",
                     detail: "The Overview groups the last 15 minutes by app and message. Click an issue to narrow History to that app.")
            HelpStep(number: "2", symbol: "dot.radiowaves.left.and.right",
                     title: "Watch problems live",
                     detail: "Start Live Log to see errors and faults as they happen. Pause keeps your list and stops new events.")
            HelpStep(number: "3", symbol: "doc.on.doc",
                     title: "Share what you found",
                     detail: "Copy Summary creates a short report with the top issues and recent crashes. Paste it into a support request.")
        }
    }

    private var scopes: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionLabel(text: "How much to show")
            Grid(alignment: .leading, horizontalSpacing: Space.lg, verticalSpacing: Space.sm) {
                ForEach(LogScope.allCases) { scope in
                    GridRow(alignment: .firstTextBaseline) {
                        Text(scope.title)
                            .font(.callout.weight(.medium))
                            .frame(width: 132, alignment: .leading)
                        Text(scope.explanation)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var shortcuts: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionLabel(text: "Keyboard shortcuts")
            Grid(alignment: .leading, horizontalSpacing: Space.lg, verticalSpacing: Space.sm) {
                ShortcutRow(keys: "⌘R", action: "Start or pause the live log")
                ShortcutRow(keys: "⇧⌘R", action: "Reload History")
                ShortcutRow(keys: "⌘K", action: "Clear the live list")
                ShortcutRow(keys: "⌘D", action: "Save the current filter")
                ShortcutRow(keys: "⌘O", action: "Open a Windows log")
                ShortcutRow(keys: "⇧⌘O", action: "Open a log archive")
                ShortcutRow(keys: "⌥⌘O", action: "Open text, XML, or JSON")
                ShortcutRow(keys: "⌥⌘H", action: "Open a HAR capture")
                ShortcutRow(keys: "⇧⌘E", action: "Export the events on this page")
                ShortcutRow(keys: "⌥⌘A", action: "Show raw fields and predicates")
                ShortcutRow(keys: "⌘,", action: "Open Settings")
            }
        }
    }

    private var windowsLogs: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionLabel(text: "Windows event logs")
            Text("Open a `.evtx` file, or an Event Viewer XML, CSV, or JSON export. Drag it onto the Windows Events page, use File > Open Windows Log, or double-click it in Finder. Everything is parsed on this Mac by the bundled Apache-2.0 parser.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 540, alignment: .leading)
            Text("Use ↑ and ↓ to move through events, drag column headers to resize columns, and drag the divider to resize the event details. Live collection from a remote Windows PC is not part of this version; export the log from Windows first.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private var dataViewer: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionLabel(text: "Text, XML & JSON")
            Text("Open a text, log, JSON, JSON Lines, XML, or plist file from the sidebar, File > Open Text, XML or JSON, by dragging it in, or by right-clicking it in Finder and choosing Open With > LogLens. LogLens pretty-prints JSON and XML automatically, shows text and log files line for line, colors the syntax, and keeps a Raw view. Press ⌘F inside the text to find.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 560, alignment: .leading)
            Text("From Finder, each file opens in its own page: Windows event logs in Windows Events, HAR captures in HAR, log archives in History, and text, XML, and JSON here.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private var harViewer: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionLabel(text: "HAR")
            Text("Open a browser HAR from the HAR page, File > Open HAR, or by dragging it in. The request table has status, method, URL, type, size, time, and start; the detail pane has headers, payload, response body, and a timing waterfall.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 560, alignment: .leading)
            Text("HAR files can contain cookies and tokens. LogLens keeps them local and warns before you copy.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private var privacy: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Image(systemName: "lock.shield")
                .foregroundStyle(.green)
            Text("LogLens reads logs on this Mac and never uploads them. There are no accounts. The only network request is the optional update check against the public GitHub release feed.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 540, alignment: .leading)
        }
        .padding(Space.md)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var footer: some View {
        HStack {
            Button {
                model.copyDiagnosticSummary()
            } label: {
                Label("Copy Diagnostic Summary", systemImage: "doc.on.doc")
            }
            Spacer()
            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
        .padding(Space.lg)
    }
}

private struct HelpStep: View {
    let number: String
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: Space.md) {
            ZStack {
                Circle().fill(Palette.accent.opacity(0.12))
                Text(number)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Palette.accentText)
            }
            .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.xs) {
                    Image(systemName: symbol)
                        .foregroundStyle(Palette.accentText)
                    Text(title)
                        .font(.callout.weight(.semibold))
                }
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 540, alignment: .leading)
            }
        }
    }
}

private struct ShortcutRow: View {
    let keys: String
    let action: String

    var body: some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(keys)
                .font(.system(.callout, design: .monospaced))
                .frame(width: 52, alignment: .leading)
            Text(action)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}
