import SwiftUI

struct CrashesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            HSplitView {
                list
                    .frame(minWidth: 300, idealWidth: 340, maxHeight: .infinity)
                detail
                    .frame(minWidth: 340, idealWidth: 440, maxWidth: 520, maxHeight: .infinity)
            }
        }
        .task {
            if model.crashes.isEmpty { model.loadCrashes() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Crashes")
    }

    private var controls: some View {
        HStack(spacing: Space.sm) {
            Button {
                model.loadCrashes()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .disabled(model.isCrashLoading)
            if model.isCrashLoading { ProgressView().controlSize(.small) }

            HStack(spacing: Space.xs) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search reports", text: Binding(
                    get: { model.searchText },
                    set: { model.searchText = $0 }))
                    .textFieldStyle(.plain)
                if !model.searchText.isEmpty {
                    Button {
                        model.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Space.sm)
            .padding(.vertical, Space.sm)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .frame(maxWidth: 320)

            Spacer()

            Text("\(model.filteredCrashes.count.formatted()) reports")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()

            Button {
                model.reveal(AppPaths.userCrashReports)
            } label: {
                Label("Reveal Folder", systemImage: "folder")
            }
            .help("Show the DiagnosticReports folder in Finder")
        }
        .padding(Space.md)
    }

    private var list: some View {
        List(model.filteredCrashes, selection: Binding(
            get: { model.selectedCrashID },
            set: { model.selectedCrashID = $0 })) { crash in
            CrashRow(crash: crash)
                .tag(crash.id)
                .listRowInsets(EdgeInsets(top: 6, leading: Space.sm, bottom: 6, trailing: Space.sm))
        }
        .listStyle(.inset)
        .overlay {
            if model.filteredCrashes.isEmpty && !model.isCrashLoading {
                ContentUnavailableView {
                    Label("No Crash Reports", systemImage: "checkmark.seal")
                } description: {
                    Text("macOS has not saved a crash report that matches this search.")
                } actions: {
                    Button("Refresh") { model.loadCrashes() }
                        .disabled(model.isCrashLoading)
                }
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let crash = model.selectedCrash {
            CrashDetailView(crash: crash)
        } else {
            ContentUnavailableView(
                "Select a report",
                systemImage: "exclamationmark.triangle",
                description: Text("Choose a crash, hang, or panic to read what happened."))
        }
    }
}

private struct CrashRow: View {
    @Environment(AppModel.self) private var model
    let crash: CrashReport

    private var symbol: String {
        let kind = crash.kind.lowercased()
        if kind.contains("panic") { return "bolt.heart" }
        if kind.contains("memory") { return "memorychip" }
        if kind.contains("unresponsive") || kind.contains("hang") { return "hourglass" }
        if kind.contains("retimer") { return "display" }
        return "exclamationmark.triangle"
    }

    private func same(_ a: String, _ b: String) -> Bool {
        a.lowercased().replacingOccurrences(of: " ", with: "")
            == b.lowercased().replacingOccurrences(of: " ", with: "")
    }

    var body: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Image(systemName: symbol)
                .foregroundStyle(.orange)
                .frame(width: 20)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.sm) {
                    Text(crash.appName)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    if !same(crash.kind, crash.appName) {
                        Text(crash.kind)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Text(crash.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if !crash.summary.isEmpty, !same(crash.summary, crash.kind), !same(crash.summary, crash.appName) {
                    Text(crash.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button("Copy Summary") { model.copy(crash) }
            Button("Reveal in Finder") { model.reveal(crash.url) }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct CrashDetailView: View {
    @Environment(AppModel.self) private var model
    let crash: CrashReport

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                header
                ExplanationCard(explanation: PlainLanguage.explain(crash: crash))
                if !crash.summary.isEmpty, crash.summary != crash.kind {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        SectionLabel(text: "Summary")
                        Text(crash.summary)
                            .font(.callout)
                            .textSelection(.enabled)
                    }
                }
                details
                if !crash.frames.isEmpty { frames }
                raw
                HStack(spacing: Space.sm) {
                    CopyButton(help: "Copy a readable crash summary") { model.copy(crash) }
                    Button {
                        model.copyRaw(crash)
                    } label: {
                        Label("Copy Raw", systemImage: "doc.plaintext")
                    }
                    .help("Copy the original crash report text")
                    Button {
                        model.reveal(crash.url)
                    } label: {
                        Label("Reveal in Finder", systemImage: "folder")
                    }
                    Spacer()
                }
            }
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                Label(crash.kind, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.orange)
                Spacer()
                Text(crash.dateText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(crash.appName)
                .font(.title2.weight(.semibold))
                .textSelection(.enabled)
            if !crash.exceptionType.isEmpty {
                Text(crash.exceptionType)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionLabel(text: "Report")
            Grid(alignment: .leading, horizontalSpacing: Space.lg, verticalSpacing: Space.sm) {
                row("Bundle", crash.bundleID)
                row("Version", crash.version)
                row("System", crash.osVersion)
                row("Source", crash.isSystem ? "System-wide" : "This user")
                row("File", crash.fileName)
            }
        }
    }

    private var frames: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            SectionLabel(text: "Where it stopped")
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(Array(crash.frames.enumerated()), id: \.offset) { _, frame in
                    Text(frame)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(Space.md)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private var raw: some View {
        DisclosureGroup {
            Text(crash.raw)
                .font(.system(.caption2, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.sm)
        } label: {
            Text("Raw crash report")
                .font(.callout.weight(.medium))
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(name)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)
            Text(value.isEmpty ? "—" : value)
                .font(.callout)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
