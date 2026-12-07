import SwiftUI

struct OverviewView: View {
    @Environment(AppModel.self) private var model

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
                quickActions
                problems
                recentCrashes
                footer
            }
            .padding(Space.xl)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .gridArea("overview")
        }
        .task {
            model.loadOverview()
            if model.crashes.isEmpty { model.loadCrashes() }
        }
        .navigationTitle("Overview")
    }

    private var hero: some View {
        HStack(spacing: Space.lg) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Palette.accent.gradient)
                Image(systemName: "text.magnifyingglass")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(Palette.onAccent)
            }
            .frame(width: 76, height: 76)
            .shadow(color: Palette.accent.opacity(0.25), radius: 8, y: 4)

            VStack(alignment: .leading, spacing: Space.xs) {
                Text("LogLens")
                    .font(.largeTitle.weight(.bold))
                Text("See what your Mac is telling you — and open Windows event logs too.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Text("\(machineName) · \(osVersion)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: Space.sm)

            if model.isLive {
                HStack(spacing: Space.xs) {
                    Circle().fill(.green).frame(width: 8, height: 8) // grid: ok, status dot
                    Text("Live").font(.callout.weight(.medium))
                }
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.sm)
                .background(.background.secondary, in: Capsule())
            }
        }
    }

    private var stats: some View {
        HStack(spacing: Space.lg) {
            StatCard(
                title: "Problems",
                value: model.overview.isScanning ? "…" : model.overview.problemCount.formatted(),
                caption: model.overview.isScanning ? "Scanning the last 15 minutes" : "Errors and faults in the last 15 minutes",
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
                caption: model.windowsImport.map { "\($0.fileName) · \($0.format)" } ?? "Open an .evtx, XML, CSV, or JSON export",
                symbol: "desktopcomputer",
                tint: .secondary,
                action: model.windowsEvents.isEmpty ? { model.presentWindowsImportPanel() } : { model.sidebar = .windows })
        }
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            SectionLabel(text: "Quick actions")
            HStack(spacing: Space.md) {
                Button {
                    model.toggleLive()
                } label: {
                    Label(model.isLive ? "Stop Live Log" : "Start Live Log",
                          systemImage: model.isLive ? "stop.fill" : "play.fill")
                        .frame(minWidth: 120)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    model.presentWindowsImportPanel()
                } label: {
                    Label("Open Windows Log", systemImage: "square.and.arrow.down")
                }
                .controlSize(.large)

                Button {
                    model.sidebar = .history
                } label: {
                    Label("Browse History", systemImage: "clock.arrow.circlepath")
                }
                .controlSize(.large)

                Button {
                    model.saveLogArchive()
                } label: {
                    Label("Save Log Archive", systemImage: "archivebox")
                }
                .controlSize(.large)

                Button {
                    model.collectSysdiagnose()
                } label: {
                    if model.isCollectingDiagnostics {
                        Label("Collecting…", systemImage: "hourglass")
                    } else {
                        Label("Collect Diagnostics", systemImage: "stethoscope")
                    }
                }
                .controlSize(.large)
                .disabled(model.isCollectingDiagnostics)
            }
        }
    }

    private var problems: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                SectionLabel(text: "Recent problems")
                if model.overview.isScanning { ProgressView().controlSize(.small) }
                Spacer()
                Button {
                    model.loadOverview(force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .help("Scan the last hour again")
                .disabled(model.overview.isScanning)
                if !model.overview.recentProblems.isEmpty {
                    Button("Show in History") { model.showOverviewProblems() }
                        .buttonStyle(.link)
                }
            }
            VStack(spacing: 0) {
                if model.overview.isScanning && model.overview.recentProblems.isEmpty {
                    HStack(spacing: Space.sm) {
                        ProgressView().controlSize(.small)
                        Text("Reading the last hour of errors and faults…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(Space.lg)
                } else if model.overview.recentProblems.isEmpty {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                        Text(model.overview.hasScanned
                             ? "No errors or faults in the last hour."
                             : "Scanning the last hour…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(Space.lg)
                } else {
                    ForEach(Array(model.overview.recentProblems.enumerated()), id: \.element.id) { index, event in
                        Button {
                            model.showOverviewProblem(event)
                        } label: {
                            EventRow(event: event)
                                .padding(.horizontal, Space.md)
                                .padding(.vertical, Space.xs)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if index < model.overview.recentProblems.count - 1 {
                            Divider().padding(.leading, Space.md)
                        }
                    }
                }
            }
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator))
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
                    Text(model.isCrashLoading ? "Reading crash reports…" : "No crash reports on this Mac.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(Space.lg)
                        .frame(maxWidth: .infinity, alignment: .leading)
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
        }
        .font(.caption)
        .foregroundStyle(.tertiary)
        .padding(.top, Space.sm)
    }
}
