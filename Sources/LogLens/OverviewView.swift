import SwiftUI

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @StateObject private var layout = WidthState()

    final class WidthState: ObservableObject {
        @Published var width: CGFloat = 0
    }

    private var machineName: String {
        Host.current().localizedName ?? "This Mac"
    }

    private var osVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xxl) {
                hero
                stats
                dashboard
            }
            .padding(Space.xl)
            .frame(maxWidth: 1_040, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { layout.width = $0 }
            .gridArea("overview")
        }
        .safeAreaInset(edge: .bottom) { footer }
        .task {
            model.loadOverview()
            if model.crashes.isEmpty { model.loadCrashes() }
        }
        .navigationTitle("Overview")
    }

    @ViewBuilder
    private var hero: some View {
        if layout.width >= 900 {
            HStack(spacing: Space.lg) {
                heroIdentity
                Spacer(minLength: Space.sm)
                heroActions
            }
        } else {
            VStack(alignment: .leading, spacing: Space.lg) {
                heroIdentity
                heroActions
            }
        }
    }

    private var heroIdentity: some View {
        HStack(spacing: Space.lg) {
            AppLogo(size: 76)

            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.sm) {
                    Text("LogLens")
                        .font(.largeTitle.weight(.bold))
                    statusPill
                }
                Text("Find what went wrong, without drowning in logs.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Text("\(machineName) · \(osVersion)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var heroActions: some View {
        HStack(spacing: Space.sm) {
            Button {
                model.toggleLive()
            } label: {
                Label(model.isLive ? "Pause Live Log"
                      : (model.liveEvents.isEmpty ? "Start Live Log" : "Resume Live Log"),
                      systemImage: model.isLive ? "pause.fill" : "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .help(model.isLive ? "Pause new events (Command-R)" : "Watch problems as they happen (Command-R)")

            Button {
                model.copyDiagnosticSummary()
            } label: {
                Label("Copy Summary", systemImage: "doc.on.doc")
            }
            .controlSize(.large)
            .help("Copy the top issues and recent crashes for a support request")
        }
    }

    @ViewBuilder
    private var statusPill: some View {
        if model.isLive {
            StatusPill(text: "Live", color: .green, symbol: "dot.radiowaves.left.and.right")
        } else if model.overview.isScanning {
            HStack(spacing: Space.xs) {
                ProgressView().controlSize(.mini)
                Text("Scanning")
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, Space.sm)
            .padding(.vertical, Space.xs)
            .background(.background.secondary, in: Capsule())
        } else if let scannedAt = model.overview.scannedAt {
            StatusPill(text: "Updated \(scannedAt.formatted(.relative(presentation: .named)))",
                       color: model.overview.problemCount > 0 ? .orange : .green,
                       symbol: model.overview.problemCount > 0 ? "exclamationmark.circle" : "checkmark.circle")
        } else {
            StatusPill(text: "Ready", color: .secondary, symbol: "circle")
        }
    }

    @ViewBuilder
    private var dashboard: some View {
        if layout.width >= 1_030 {
            HStack(alignment: .top, spacing: Space.xxl) {
                topIssues
                    .frame(width: 580)
                VStack(spacing: Space.xxl) {
                    quickActions
                    recentCrashes
                }
                .frame(width: 420)
            }
        } else {
            VStack(spacing: Space.xxl) {
                topIssues
                quickActions
                recentCrashes
            }
        }
    }

    private var stats: some View {
        HStack(spacing: Space.lg) {
            StatCard(
                title: "Problems",
                value: model.overview.isScanning ? "…" : model.overview.problemCount.formatted(),
                caption: model.overview.isScanning
                    ? "Scanning the last 15 minutes"
                    : "\(model.overview.faultCount.formatted()) faults · \(model.overview.errorCount.formatted()) errors in 15m",
                symbol: "exclamationmark.triangle",
                tint: .orange,
                action: { model.showOverviewProblems() })

            StatCard(
                title: "Crash reports",
                value: model.isCrashLoading ? "…" : model.crashes.count.formatted(),
                caption: "Saved by macOS for this user and the system",
                symbol: "exclamationmark.triangle.fill",
                tint: .red,
                action: { model.sidebar = .crashes })

            StatCard(
                title: "Windows events",
                value: model.windowsEvents.isEmpty ? "None" : model.windowsEvents.count.formatted(),
                caption: model.windowsImport.map { "\($0.fileName) · \($0.format)" }
                    ?? "Open an .evtx, XML, CSV, or JSON export",
                symbol: "desktopcomputer",
                tint: .secondary,
                action: model.windowsEvents.isEmpty
                    ? { model.presentWindowsImportPanel() }
                    : { model.sidebar = .windows })
        }
    }

    private var topIssues: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                SectionLabel(text: "Top issues")
                if model.overview.isScanning && !model.overview.topIssues.isEmpty {
                    ProgressView().controlSize(.mini)
                }
                Spacer()
                Button {
                    model.loadOverview(force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .help("Scan the last 15 minutes again")
                .disabled(model.overview.isScanning)
                .accessibilityLabel("Scan again")

                Button("View all problems") { model.showOverviewProblems() }
                    .buttonStyle(.link)
            }

            Text("Grouped by app and message, most frequent first. Click one to narrow History.")
                .font(.caption)
                .foregroundStyle(.secondary)

            VStack(spacing: 0) {
                if model.overview.isScanning && model.overview.topIssues.isEmpty {
                    HStack(spacing: Space.sm) {
                        ProgressView().controlSize(.small)
                        Text("Reading the last 15 minutes of errors and faults…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(Space.lg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else if model.overview.topIssues.isEmpty {
                    HStack(spacing: Space.md) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.title2)
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.overview.hasScanned ? "No errors or faults in the last 15 minutes" : "Ready to scan")
                                .font(.callout.weight(.medium))
                            Text("That is the quiet we like to see.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Scan again") { model.loadOverview(force: true) }
                            .disabled(model.overview.isScanning)
                    }
                    .padding(Space.lg)
                } else {
                    ForEach(Array(model.overview.topIssues.enumerated()), id: \.element.id) { index, issue in
                        IssueRow(issue: issue)
                        if index < model.overview.topIssues.count - 1 {
                            Divider().padding(.leading, Space.xxl)
                        }
                    }
                }
            }
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator)
            }
        }
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            SectionLabel(text: "Quick actions")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: Space.md)],
                      spacing: Space.md) {
                ActionTile(
                    title: model.isLive ? "Pause Live" : (model.liveEvents.isEmpty ? "Start Live" : "Resume Live"),
                    subtitle: model.isLive ? "Stop new events; your list stays" : "Watch problems as they happen",
                    symbol: model.isLive ? "pause.fill" : "play.fill",
                    action: { model.toggleLive() })

                ActionTile(title: "Open Log",
                           subtitle: "Read .evtx, XML, CSV, or JSON",
                           symbol: "square.and.arrow.down",
                           action: { model.presentWindowsImportPanel() })

                ActionTile(title: "History",
                           subtitle: "Look back at a time range",
                           symbol: "clock.arrow.circlepath",
                           action: { model.sidebar = .history })

                ActionTile(title: "Save Archive",
                           subtitle: "Collect logs you can reopen",
                           symbol: "archivebox",
                           action: { model.saveLogArchive() })

                ActionTile(title: "Diagnostics",
                           subtitle: "Full sysdiagnose for support",
                           symbol: "stethoscope",
                           isBusy: model.isCollectingDiagnostics,
                           action: { model.collectSysdiagnose() })
                    .disabled(model.isCollectingDiagnostics)

                ActionTile(title: "Copy Summary",
                           subtitle: "Top issues and crashes as text",
                           symbol: "doc.on.doc",
                           action: { model.copyDiagnosticSummary() })
            }
        }
    }

    private var recentCrashes: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                SectionLabel(text: "Recent crash reports")
                Spacer()
                if !model.crashes.isEmpty {
                    Button("Show All") { model.sidebar = .crashes }
                        .buttonStyle(.link)
                }
            }
            VStack(spacing: 0) {
                if model.crashes.isEmpty {
                    HStack(spacing: Space.sm) {
                        Image(systemName: model.isCrashLoading ? "hourglass" : "checkmark.seal.fill")
                            .foregroundStyle(model.isCrashLoading ? Color.secondary : Color.green)
                        Text(model.isCrashLoading ? "Reading crash reports…" : "No crash reports on this Mac.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Refresh") { model.loadCrashes() }
                            .disabled(model.isCrashLoading)
                    }
                    .padding(Space.lg)
                } else {
                    ForEach(Array(model.crashes.prefix(3).enumerated()), id: \.element.id) { index, crash in
                        Button {
                            model.selectedCrashID = crash.id
                            model.sidebar = .crashes
                        } label: {
                            HStack(spacing: Space.sm) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(crash.appName).font(.callout.weight(.medium))
                                    Text(crash.kind).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(crash.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, Space.md)
                            .padding(.vertical, Space.sm)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if index < min(model.crashes.count, 3) - 1 {
                            Divider().padding(.leading, Space.md)
                        }
                    }
                }
            }
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator))
        }
    }

    private var footer: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "lock.shield")
            Text("LogLens reads logs on this Mac and never uploads them.")
            Spacer()
            Button("Help") { model.isHelpPresented = true }
                .buttonStyle(.link)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.xl)
        .padding(.vertical, Space.sm)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

private struct StatusPill: View {
    let text: String
    let color: Color
    let symbol: String

    var body: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: symbol)
                .foregroundStyle(color)
            Text(text)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs)
        .background(.background.secondary, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

private struct IssueRow: View {
    @Environment(AppModel.self) private var model
    let issue: IssueGroup
    @StateObject private var hover = HoverState()

    var body: some View {
        Button {
            model.showIssue(issue)
        } label: {
            HStack(alignment: .top, spacing: Space.md) {
                ZStack {
                    Circle().fill(issue.level.color.opacity(0.14))
                    Image(systemName: issue.level.symbol)
                        .font(.callout)
                        .foregroundStyle(issue.level.color)
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Space.sm) {
                        Text(issue.process)
                            .font(.callout.weight(.semibold))
                            .lineLimit(1)
                        Text(issue.level.title)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(issue.level.color)
                        Spacer(minLength: Space.xs)
                        Text(issue.count.formatted())
                            .font(.caption.monospacedDigit())
                            .padding(.horizontal, Space.sm)
                            .padding(.vertical, 1)
                            .background(issue.level.color.opacity(0.12), in: Capsule())
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Text(issue.sample)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Last seen \(issue.lastSeenText)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .background(hover.isHovering ? Color.primary.opacity(0.04) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
        .help("Show \(issue.process) in History")
        .contextMenu {
            Button("Show in History") { model.showIssue(issue) }
            Button("Copy Issue") { model.copyIssue(issue) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(issue.process), \(issue.level.title), \(issue.count) events. \(issue.sample)")
    }
}

