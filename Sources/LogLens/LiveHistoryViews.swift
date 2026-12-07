import SwiftUI

struct LiveLogsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            HSplitView {
                EventTable(events: model.filteredLive, selection: Binding(
                    get: { model.selectedLiveID },
                    set: { model.selectedLiveID = $0 }),
                    emptyMessage: "Press Start, or adjust the filters.")
                    .frame(minWidth: 480)
                detail
                    .frame(minWidth: 300, idealWidth: 380, maxWidth: 460)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: model.scope) { _, _ in model.restartLiveIfNeeded() }
        .navigationTitle("Live Logs")
    }

    private var controls: some View {
        VStack(spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Button {
                    model.toggleLive()
                } label: {
                    Label(model.isLive ? "Stop" : "Start", systemImage: model.isLive ? "stop.fill" : "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .help(model.isLive ? "Stop streaming (Command-R)" : "Start streaming (Command-R)")

                status

                Spacer(minLength: Space.sm)

                Text(countText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            HStack(spacing: Space.sm) {
                searchField
                scopePicker
                FilterPopover { model.restartLiveIfNeeded() }
                Button {
                    model.saveCurrentFilter()
                } label: {
                    Label("Save", systemImage: "bookmark")
                }
                .help("Save this filter (Command-D)")
                .disabled(model.searchText.trimmed.isEmpty && model.processFilter.trimmed.isEmpty
                          && model.subsystemFilter.trimmed.isEmpty)

                Button {
                    model.clearLive()
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .help("Clear the live log (Command-K)")
                .disabled(model.liveEvents.isEmpty)
            }
        }
        .padding(Space.md)
    }

    private var searchField: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search the live log", text: Binding(
                get: { model.searchText },
                set: { model.searchText = $0 }))
                .textFieldStyle(.plain)
            if !model.searchText.isEmpty {
                Button {
                    model.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear the search")
            }
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.sm)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .frame(maxWidth: 420)
    }

    private var scopePicker: some View {
        Picker("Show", selection: Binding(
            get: { model.scope },
            set: { model.scope = $0 })) {
            ForEach(LogScope.allCases) { scope in
                Text(scope.title).tag(scope)
            }
        }
        .pickerStyle(.menu)
        .help("How much detail to include")
    }

    private var status: some View {
        HStack(spacing: Space.xs) {
            Circle()
                .fill(model.isLive ? Color.green : Color.secondary)
                .frame(width: 8, height: 8) // grid: ok, a status dot
            Text(model.isLive ? "Live" : (model.liveEvents.isEmpty ? "Not started" : "Paused"))
                .font(.callout.weight(.medium))
                .foregroundStyle(model.isLive ? .primary : .secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(model.isLive ? "Live logging is running" : "Live logging is stopped")
    }

    private var countText: String {
        let shown = model.filteredLive.count
        let total = model.liveEvents.count
        if shown == total { return "\(total.formatted()) events" }
        return "\(shown.formatted()) of \(total.formatted()) events"
    }

    @ViewBuilder
    private var detail: some View {
        if let event = model.selectedLiveEvent {
            EventDetailView(event: event)
        } else {
            ContentUnavailableView(
                "Select an event",
                systemImage: "sidebar.right",
                description: Text("Choose a row to read the full message and what it usually means."))
        }
    }
}

struct HistoryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            HSplitView {
                EventTable(events: model.filteredHistory, selection: Binding(
                    get: { model.selectedHistoryID },
                    set: { model.selectedHistoryID = $0 }),
                    isLoading: model.isHistoryLoading,
                    emptyMessage: "Press Show with a wider range, or adjust the filters.")
                    .frame(minWidth: 480)
                detail
                    .frame(minWidth: 300, idealWidth: 380, maxWidth: 460)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let duration = model.historyDuration {
                footer(duration)
            }
        }
        .task {
            if model.historyEvents.isEmpty && !model.isHistoryLoading {
                model.loadHistory()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: model.scope) { _, _ in
            model.loadHistory()
        }
        .onChange(of: model.range) { _, _ in
            if model.historyArchive == nil { model.loadHistory() }
        }
        .onChange(of: model.searchText) { _, _ in
            model.scheduleHistoryReload()
        }
        .navigationTitle("History")
    }

    private var controls: some View {
        VStack(spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                if let archive = model.historyArchive {
                    HStack(spacing: Space.xs) {
                        Image(systemName: "archivebox")
                        Text(archive.lastPathComponent).lineLimit(1)
                        Button {
                            model.closeArchive()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.plain)
                        .help("Close the archive")
                    }
                    .font(.callout)
                    .padding(.horizontal, Space.sm)
                    .padding(.vertical, 4)
                    .background(.background.secondary, in: Capsule())
                } else {
                    Picker("Time", selection: Binding(
                        get: { model.range },
                        set: { model.range = $0 })) {
                        ForEach(DateRangePreset.allCases) { range in
                            Text(range.title).tag(range)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(width: 168)
                }

                Button {
                    if model.isHistoryLoading {
                        model.cancelHistory()
                    } else {
                        model.loadHistory()
                    }
                } label: {
                    Label(model.isHistoryLoading ? "Stop" : "Show",
                          systemImage: model.isHistoryLoading ? "stop.fill" : "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: [.command])
                .help(model.isHistoryLoading ? "Cancel this query" : "Run the query (Command-Return)")

                if model.isHistoryLoading {
                    ProgressView().controlSize(.small)
                }

                Spacer(minLength: Space.sm)

                Text(countText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            HStack(spacing: Space.sm) {
                searchField
                scopePicker
                FilterPopover { model.loadHistory() }
                Button {
                    model.saveCurrentFilter()
                } label: {
                    Label("Save", systemImage: "bookmark")
                }
                .help("Save this filter (Command-D)")
                .disabled(model.searchText.trimmed.isEmpty)

                Button {
                    model.presentOpenArchivePanel()
                } label: {
                    Label("Open Archive", systemImage: "archivebox")
                }
                .help("Open a .logarchive saved by Console or LogLens")
            }
        }
        .padding(Space.md)
    }

    private var searchField: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search these events", text: Binding(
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
                .help("Clear the search")
            }
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.sm)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .frame(maxWidth: 420)
    }

    private var scopePicker: some View {
        Picker("Show", selection: Binding(
            get: { model.scope },
            set: { model.scope = $0 })) {
            ForEach(LogScope.allCases) { scope in
                Text(scope.title).tag(scope)
            }
        }
        .pickerStyle(.menu)
        .help("How much detail to include")
    }

    private var countText: String {
        let shown = model.filteredHistory.count
        let total = model.historyEvents.count
        if model.isHistoryLoading {
            return model.historyProgress > 0 ? "Loading… \(model.historyProgress.formatted()) events" : "Loading…"
        }
        if shown == total { return "\(total.formatted()) events" }
        return "\(shown.formatted()) of \(total.formatted()) events"
    }

    private func footer(_ duration: TimeInterval) -> some View {
        HStack(spacing: Space.sm) {
            Group {
                if let archive = model.historyArchive {
                    Text("Read \(archive.lastPathComponent) in \(duration.formatted(.number.precision(.fractionLength(1)))) s")
                } else {
                    Text("Queried \(model.range.title.lowercased()) in \(duration.formatted(.number.precision(.fractionLength(1)))) s")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Spacer()
            Text("Everything stays on this Mac")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    @ViewBuilder
    private var detail: some View {
        if let event = model.selectedHistoryEvent {
            EventDetailView(event: event)
        } else {
            ContentUnavailableView(
                "Select an event",
                systemImage: "sidebar.right",
                description: Text("Choose a row to read the full message and what it usually means."))
        }
    }
}
