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
                    EventTable(events: model.filteredWindows, selection: Binding(
                        get: { model.selectedWindowsID },
                        set: { model.selectedWindowsID = $0 }),
                        showEventID: true,
                        processWidth: 200,
                        processHeader: "Source")
                        .frame(minWidth: 480)
                    detail
                        .frame(minWidth: 300, idealWidth: 380, maxWidth: 460)
                }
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
            Text("LogLens reads Windows Event Viewer exports on this Mac: .evtx files, or XML, CSV, and JSON exports. Drag one here or choose a file.")
        } actions: {
            Button {
                model.presentWindowsImportPanel()
            } label: {
                Label("Open Windows Log…", systemImage: "folder")
            }
            .buttonStyle(.borderedProminent)
            Text("Nothing is uploaded. The file is read locally.")
                .font(.caption)
                .foregroundStyle(.secondary)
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

                Text("\(model.filteredWindows.count.formatted()) of \(model.windowsEvents.count.formatted())")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Button(role: .destructive) {
                    model.closeWindowsImport()
                } label: {
                    Label("Close", systemImage: "xmark")
                }
                .help("Close this import")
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
                    }
                }
                .padding(.horizontal, Space.sm)
                .padding(.vertical, Space.sm)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .frame(maxWidth: 440)

                Picker("Show", selection: Binding(
                    get: { model.scope },
                    set: { model.scope = $0 })) {
                    ForEach(LogScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                .pickerStyle(.menu)

                FilterPopover { }

                Spacer()

                if let url = model.windowsSourceURL {
                    Button {
                        model.reveal(url)
                    } label: {
                        Label("Reveal File", systemImage: "folder")
                    }
                }
            }
        }
        .padding(Space.md)
    }

    @ViewBuilder
    private var detail: some View {
        if let event = model.selectedWindowsEvent {
            EventDetailView(event: event)
        } else {
            ContentUnavailableView(
                "Select an event",
                systemImage: "sidebar.right",
                description: Text("Choose a row to see the Event Viewer fields."))
        }
    }
}
