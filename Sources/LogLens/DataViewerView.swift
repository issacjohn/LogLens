import SwiftUI

struct DataViewerView: View {
    @Environment(AppModel.self) private var model

    private var viewer: DataViewerModel { model.dataViewer }

    var body: some View {
        Group {
            if viewer.isLoading {
                VStack(spacing: Space.md) {
                    ProgressView()
                    Text("Reading and formatting…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let document = viewer.document {
                content(document)
            } else if let error = viewer.error {
                errorView(error)
            } else {
                empty
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            model.openFile(url)
            return true
        }
        .navigationTitle("Text, XML & JSON")
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("Open text, XML, or JSON", systemImage: "doc.text")
        } description: {
            VStack(spacing: Space.xs) {
                Text("LogLens pretty-prints JSON and XML automatically and shows text and log files line for line.")
                Text("Drag a .log, .txt, .json, .jsonl, .ndjson, .xml, or .plist file here, or right-click a file in Finder and choose Open With > LogLens.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
        } actions: {
            Button {
                model.presentDataOpenPanel()
            } label: {
                Label("Open Text, XML or JSON…", systemImage: "folder")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func errorView(_ message: String) -> some View {
        ContentUnavailableView {
            Label("Could not open the file", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Open Another…") { model.presentDataOpenPanel() }
                .buttonStyle(.borderedProminent)
        }
    }

    private func content(_ document: DataDocument) -> some View {
        VStack(spacing: 0) {
            controls
            Divider()
            CodeTextView(text: viewer.text,
                         format: document.format,
                         wrapLines: viewer.wrapLines,
                         highlight: viewer.highlight)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor))
            Divider()
            footer
        }
    }

    private var controls: some View {
        HStack(spacing: Space.sm) {
            HStack(spacing: Space.xs) {
                Image(systemName: documentSymbol)
                Text(viewer.displayName)
                    .lineLimit(1)
                Text("·").foregroundStyle(.tertiary)
                Text(viewer.formatTitle)
                Text("·").foregroundStyle(.tertiary)
                Text(viewer.byteText)
                    .monospacedDigit()
            }
            .font(.caption)
            .padding(.horizontal, Space.sm)
            .padding(.vertical, Space.xs)
            .background(.background.secondary, in: Capsule())

            Spacer(minLength: Space.sm)

            if viewer.canShowRaw {
                Picker("View", selection: Binding(
                    get: { viewer.showRaw },
                    set: { viewer.showRaw = $0 })) {
                    Text("Formatted").tag(false)
                    Text("Raw").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 180)
                .help("Switch between the pretty-printed and original text")
            }

            Toggle("Wrap", isOn: Binding(
                get: { viewer.wrapLines },
                set: { viewer.wrapLines = $0 }))
                .toggleStyle(.checkbox)
                .help("Wrap long lines")

            Toggle("Colors", isOn: Binding(
                get: { viewer.highlight },
                set: { viewer.highlight = $0 }))
                .toggleStyle(.checkbox)
                .help("Syntax colors")

            Button {
                viewer.copy()
                model.banner = Banner(message: "Copied the \(viewer.showRaw ? "raw" : "formatted") text.", kind: .info)
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            .help("Copy the current view")

            Button {
                if let error = viewer.saveCopy() {
                    model.banner = Banner(message: error, kind: .error)
                }
            } label: {
                Label("Save", systemImage: "square.and.arrow.down")
            }
            .help("Save a copy of the current text")

            if let source = viewer.sourceURL {
                Button {
                    model.reveal(source)
                } label: {
                    Label("Reveal", systemImage: "folder")
                }
                .help("Show the file in Finder")
            }

            Button {
                viewer.clear()
            } label: {
                Label("Close", systemImage: "xmark")
            }
            .help("Close this file")
        }
        .padding(Space.md)
    }

    private var documentSymbol: String {
        switch viewer.format {
        case .json?: "curlybraces"
        case .xml?: "chevron.left.slash.chevron.right"
        default: "doc.text"
        }
    }

    private var footer: some View {
        HStack(spacing: Space.sm) {
            Text("\(viewer.formatTitle) · \(viewer.byteText) · \(viewer.lineText)")
                .monospacedDigit()
            if viewer.document?.truncated == true {
                Text("·")
                Text("Preview truncated")
                    .foregroundStyle(.orange)
            }
            if viewer.showRaw {
                Text("· Raw text")
            } else if viewer.format == .text {
                Text("· Plain text")
            } else {
                Text("· Formatted automatically")
            }
            Spacer()
            Text("Click the text and press ⌘F to find")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
