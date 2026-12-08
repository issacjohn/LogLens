import SwiftUI

struct WindowsEventsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            if model.windowsEvents.isEmpty {
                empty
            } else {
                controls
                Divider()
                HSplitView {
                    WindowsEventTable(events: model.windowsVisibleEvents, selection: Binding(
                        get: { model.selectedWindowsID },
                        set: { model.selectedWindowsID = $0 }),
                        emptyMessage: model.windowsLevels.isEmpty
                            ? "Select at least one level above."
                            : "No events match the current filters.",
                        emptyActionTitle: model.windowsLevels.isEmpty ? "Show All Levels" : "Clear Filters",
                        emptyAction: {
                            model.windowsLevels = Set(LogLevel.allCases)
                            model.windowsChannel = ""
                            model.searchText = ""
                            model.processFilter = ""
                            model.subsystemFilter = ""
                            model.customPredicate = ""
                        })
                        .frame(minWidth: 480, idealWidth: 700, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    detail
                        .frame(minWidth: 280, idealWidth: 380, maxHeight: .infinity)
                }
                footer
            }
        }
        .overlay {
            if model.isImportingWindows {
                ZStack {
                    Color.black.opacity(0.08).ignoresSafeArea()
                    ProgressView("Reading the Windows log…")
                        .padding(Space.xl)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .onChange(of: model.searchText) { _, _ in model.resetWindowsView() }
        .onChange(of: model.processFilter) { _, _ in model.resetWindowsView() }
        .onChange(of: model.subsystemFilter) { _, _ in model.resetWindowsView() }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            model.importWindowsLog(url)
            return true
        }
        .navigationTitle("Windows Events")
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("Open a Windows Event Log", systemImage: "desktopcomputer")
        } description: {
            VStack(spacing: Space.xs) {
                Text("LogLens reads Windows Event Viewer exports on this Mac: .evtx files, or XML, CSV, and JSON exports. Drag one here or choose a file.")
                Text("Nothing is uploaded. The file is read locally.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        } actions: {
            Button {
                model.presentWindowsImportPanel()
            } label: {
                Label("Open Windows Log…", systemImage: "folder")
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var controls: some View {
        VStack(spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Button {
                    model.presentWindowsImportPanel()
                } label: {
                    Label("Import", systemImage: "square.and.arrow.down")
                }
                .help("Open another Windows log (Command-O)")

                if let summary = model.windowsImport {
                    HStack(spacing: Space.xs) {
                        Image(systemName: "doc.text")
                        Text(summary.fileName).lineLimit(1)
                        Text("·").foregroundStyle(.tertiary)
                        Text(summary.format)
                        Text("·").foregroundStyle(.tertiary)
                        Text("\(summary.count.formatted()) events")
                            .monospacedDigit()
                        if summary.truncated {
                            Text("· first \(WindowsLogImporter.maximumEvents.formatted())")
                                .foregroundStyle(.orange)
                        }
                    }
                    .font(.caption)
                    .padding(.horizontal, Space.sm)
                    .padding(.vertical, 4)
                    .background(.background.secondary, in: Capsule())
                }

                Spacer(minLength: Space.sm)

                Button {
                    model.closeWindowsImport()
                } label: {
                    Label("Close Log", systemImage: "xmark")
                }
                .help("Close this import and return to the empty page")
            }

            HStack(spacing: Space.sm) {
                HStack(spacing: Space.xs) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search events, providers, event IDs", text: Binding(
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
                        .accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, Space.sm)
                .padding(.vertical, Space.sm)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .frame(maxWidth: 440)

                if model.windowsChannels.count > 1 {
                    Picker("Channel", selection: Binding(
                        get: { model.windowsChannel },
                        set: { model.windowsChannel = $0 })) {
                        Text("All Channels").tag("")
                        ForEach(model.windowsChannels) { channel in
                            Text("\(channel.name) (\(channel.count.formatted()))").tag(channel.name)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: 280)
                    .help("Show one channel at a time")
                }

                FilterPopover(processLabel: "Source", processPrompt: "csc_zta_agent", showSubsystem: false, showPredicate: false) { }

                Spacer()

                if let url = model.windowsSourceURL {
                    Button {
                        model.reveal(url)
                    } label: {
                        Label("Reveal File", systemImage: "folder")
                    }
                }
            }

            WindowsLevelChips()

            ActiveFilterChips(processLabel: "Source", showPredicate: false, onChange: { })
        }
        .padding(Space.md)
    }

    private var footer: some View {
        HStack(spacing: Space.sm) {
            let visible = model.windowsVisibleEvents.count
            let filtered = model.filteredWindows.count
            let total = model.windowsEvents.count
            Text("Showing \(visible.formatted()) of \(filtered.formatted()) filtered · \(total.formatted()) total")
                .monospacedDigit()
            if filtered > visible {
                Button("Show More") { model.showMoreWindows() }
                    .buttonStyle(.link)
                    .font(.caption)
                    .help("Add 5,000 more events to the table")
            }
            if !model.windowsLevels.isEmpty, model.windowsLevels != Set(LogLevel.allCases) {
                let active = model.windowsLevels
                    .filter { (model.windowsLevelCounts[$0] ?? 0) > 0 }
                    .sorted { $0.severity > $1.severity }
                    .map(\.windowsTitle)
                if !active.isEmpty {
                    Text("·")
                    Text(active.joined(separator: ", "))
                }
            }
            Spacer()
            if let summary = model.windowsImport {
                Text("\(summary.format) · imported \(summary.date.formatted(date: .omitted, time: .shortened))")
            }
            Text("· Parsed locally")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    @ViewBuilder
    private var detail: some View {
        if let event = model.selectedWindowsEvent {
            WindowsEventDetailView(event: event)
        } else {
            ContentUnavailableView(
                "Select an event",
                systemImage: "sidebar.right",
                description: Text("Choose a row to see the Event Viewer fields."))
        }
    }
}
