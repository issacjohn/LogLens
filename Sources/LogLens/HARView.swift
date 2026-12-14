import SwiftUI

struct HARView: View {
    @Environment(AppModel.self) private var model

    private var viewer: HARViewerModel { model.harViewer }

    var body: some View {
        Group {
            if viewer.isLoading {
                VStack(spacing: Space.md) {
                    ProgressView()
                    Text("Reading the HAR file…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let archive = viewer.archive {
                content(archive)
            } else if let error = viewer.error {
                errorView(error)
            } else {
                empty
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            model.openHARFile(url)
            return true
        }
        .navigationTitle("HAR")
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("Open a HAR file", systemImage: "network")
        } description: {
            VStack(spacing: Space.xs) {
                Text("Export from a browser's Network panel (Save all as HAR), then open it here.")
                Text("LogLens shows requests, status, headers, payloads, response bodies, and timings.")
                Text("HAR files often contain cookies and tokens. Everything stays on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        } actions: {
            Button {
                model.presentHAROpenPanel()
            } label: {
                Label("Open HAR…", systemImage: "folder")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func errorView(_ message: String) -> some View {
        ContentUnavailableView {
            Label("Could not open the HAR file", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Open Another…") { model.presentHAROpenPanel() }
                .buttonStyle(.borderedProminent)
        }
    }

    private func content(_ archive: HARArchive) -> some View {
        VStack(spacing: 0) {
            controls(archive)
            Divider()
            HSplitView {
                table
                    .frame(minWidth: 720, idealWidth: 820, maxWidth: .infinity,
                           maxHeight: .infinity, alignment: .top)
                detail
                    .frame(minWidth: 320, idealWidth: 380, maxHeight: .infinity)
            }
            Divider()
            footer(archive)
        }
        .onChange(of: viewer.searchText) { _, _ in viewer.ensureSelection() }
        .onChange(of: viewer.statusFilter) { _, _ in viewer.ensureSelection() }
        .onChange(of: viewer.kindFilter) { _, _ in viewer.ensureSelection() }
        .onChange(of: viewer.sort) { _, _ in viewer.ensureSelection() }
    }

    private func controls(_ archive: HARArchive) -> some View {
        VStack(spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                HStack(spacing: Space.xs) {
                    Image(systemName: "network")
                    Text(viewer.displayName).lineLimit(1)
                    Text("·").foregroundStyle(.tertiary)
                    Text("HAR")
                    Text("·").foregroundStyle(.tertiary)
                    Text("\(archive.entries.count.formatted()) requests")
                        .monospacedDigit()
                }
                .font(.caption)
                .padding(.horizontal, Space.sm)
                .padding(.vertical, Space.xs)
                .background(.background.secondary, in: Capsule())

                HStack(spacing: Space.xs) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search URL or headers", text: Binding(
                        get: { viewer.searchText },
                        set: { viewer.searchText = $0 }))
                        .textFieldStyle(.plain)
                    if !viewer.searchText.isEmpty {
                        Button {
                            viewer.searchText = ""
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
                .frame(maxWidth: 300)

                Picker("Status", selection: Binding(
                    get: { viewer.statusFilter },
                    set: { viewer.statusFilter = $0 })) {
                    ForEach(HARStatusFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .pickerStyle(.menu)
                .help("Filter by response status")

                Picker("Type", selection: Binding(
                    get: { viewer.kindFilter },
                    set: { viewer.kindFilter = $0 })) {
                    Text("All types").tag(HARResourceKind?.none)
                    ForEach(kinds(in: archive)) { kind in
                        Text(kind.title).tag(Optional(kind))
                    }
                }
                .pickerStyle(.menu)
                .help("Filter by resource type")

                Picker("Sort", selection: Binding(
                    get: { viewer.sort },
                    set: { viewer.sort = $0 })) {
                    ForEach(HARSort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
                .pickerStyle(.menu)
                .help("Sort requests")

                Spacer(minLength: Space.sm)

                Button {
                    model.presentHAROpenPanel()
                } label: {
                    Label("Open", systemImage: "folder")
                }
                .help("Open another HAR file")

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
                .help("Close this HAR file")
            }

            summary(archive)
        }
        .padding(Space.md)
    }

    private func summary(_ archive: HARArchive) -> some View {
        let summary = archive.summary
        return HStack(spacing: Space.sm) {
            Text("\(viewer.entries.count.formatted()) shown")
                .monospacedDigit()
            Text("·").foregroundStyle(.tertiary)
            Text("\(summary.count.formatted()) requests")
            Text("·").foregroundStyle(.tertiary)
            Text("\(summary.transferred.formatted()) bytes transferred")
                .monospacedDigit()
            Text("·").foregroundStyle(.tertiary)
            Text(HARFormat.duration(summary.span * 1_000))
            Spacer()
            statusChip("2xx", summary.success, .green)
            statusChip("3xx", summary.redirect, .blue)
            statusChip("4xx", summary.clientError, .orange)
            statusChip("5xx", summary.serverError, .red)
            if summary.errors > 0 { statusChip("ERR", summary.errors, .red) }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func statusChip(_ title: String, _ count: Int, _ color: Color) -> some View {
        HStack(spacing: Space.xs) {
            Circle().fill(color).frame(width: 6, height: 6) // grid: ok, status dot
            Text("\(count) \(title)")
                .monospacedDigit()
        }
        .opacity(count > 0 ? 1 : 0.45)
    }

    private func kinds(in archive: HARArchive) -> [HARResourceKind] {
        let present = Set(archive.entries.map(\.kind))
        return HARResourceKind.allCases.filter { present.contains($0) }
    }

    private var table: some View {
        Table(viewer.entries, selection: Binding(
            get: { viewer.selectedID },
            set: { viewer.selectedID = $0 })) {
            TableColumn("Status") { entry in
                HStack(spacing: Space.xs) {
                    Circle().fill(entry.statusClass.color).frame(width: 7, height: 7) // grid: ok, status dot
                    Text(entry.error ?? (entry.response.status == 0 ? "ERR" : String(entry.response.status)))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(entry.statusClass.color)
                }
            }
            .width(min: 58, ideal: 64)

            TableColumn("Method") { entry in
                Text(entry.request.method)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
            }
            .width(min: 56, ideal: 60)

            TableColumn("URL") { entry in
                Text(entry.displayURL)
                    .lineLimit(1)
                    .help(entry.request.url)
            }
            .width(min: 180, ideal: 260)

            TableColumn("Type") { entry in
                HStack(spacing: Space.xs) {
                    Image(systemName: entry.kind.symbol)
                    Text(entry.kind.title)
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 80)

            TableColumn("Size") { entry in
                Text(entry.sizeText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .width(min: 58, ideal: 68)

            TableColumn("Time") { entry in
                Text(entry.durationText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .width(min: 58, ideal: 68)

            TableColumn("Started") { entry in
                Text(entry.started, format: .dateTime.hour().minute().second())
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .width(min: 64, ideal: 72)
        }
        .tableStyle(InsetTableStyle(alternatesRowBackgrounds: false))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if viewer.entries.isEmpty {
                ContentUnavailableView {
                    Label("No Requests", systemImage: "network.slash")
                } description: {
                    Text("No requests match these filters.")
                } actions: {
                    Button("Clear Filters") {
                        viewer.searchText = ""
                        viewer.statusFilter = .all
                        viewer.kindFilter = nil
                        viewer.ensureSelection()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let entry = viewer.selectedEntry {
            HAREntryDetail(entry: entry, viewer: viewer)
        } else {
            ContentUnavailableView(
                "Select a request",
                systemImage: "sidebar.right",
                description: Text("Choose a request to inspect headers, payload, response, and timings."))
        }
    }

    private func footer(_ archive: HARArchive) -> some View {
        HStack(spacing: Space.sm) {
            Text("\(viewer.entries.count.formatted()) of \(archive.entries.count.formatted()) requests")
                .monospacedDigit()
            if archive.truncated {
                Text("· First \(HARParser.maximumEntries.formatted()) shown")
                    .foregroundStyle(.orange)
            }
            Spacer()
            Text("HAR can contain cookies and tokens · everything stays local")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

private struct HAREntryDetail: View {
    @Environment(AppModel.self) private var model
    let entry: HAREntry
    let viewer: HARViewerModel
    @StateObject private var tabs = TabState()

    enum Tab: String, CaseIterable, Identifiable {
        case overview, headers, payload, response, timings
        var id: String { rawValue }
        var title: String {
            switch self {
            case .overview: "Overview"
            case .headers: "Headers"
            case .payload: "Payload"
            case .response: "Response"
            case .timings: "Timings"
            }
        }
    }

    final class TabState: ObservableObject {
        @Published var tab: Tab = .overview
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Picker("", selection: Binding(
                get: { tabs.tab },
                set: { tabs.tab = $0 })) {
                ForEach(Tab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, Space.lg)
            .padding(.bottom, Space.sm)

            Divider()

            Group {
                switch tabs.tab {
                case .overview: overview
                case .headers: headers
                case .payload: payload
                case .response: response
                case .timings: timings
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            Divider()
            actions
        }
        .background(.background)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Text(entry.request.method)
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, Space.sm)
                    .padding(.vertical, 2)
                    .background(entry.statusClass.color.opacity(0.13), in: Capsule())
                Text(entry.response.status == 0 ? "ERR" : "\(entry.response.status) \(entry.response.statusText)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(entry.statusClass.color)
                Spacer()
                Text(entry.durationText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text(entry.request.url)
                .font(.callout.weight(.medium))
                .textSelection(.enabled)
                .lineLimit(3)
            Text("\(entry.kind.title) · \(entry.sizeText)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(Space.lg)
    }

    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                SectionLabel(text: "Request")
                Grid(alignment: .leading, horizontalSpacing: Space.lg, verticalSpacing: Space.sm) {
                    row("URL", entry.request.url)
                    row("Method", entry.request.method)
                    row("Status", entry.response.status == 0 ? entry.error ?? "Error" : "\(entry.response.status) \(entry.response.statusText)")
                    row("Protocol", entry.response.httpVersion)
                    row("Type", entry.kind.title)
                    row("Started", entry.started.formatted(date: .abbreviated, time: .standard))
                    row("Duration", entry.durationText)
                    row("Remote address", entry.serverIPAddress)
                    row("Connection", entry.connection)
                    if !entry.priority.isEmpty { row("Priority", entry.priority) }
                    if !entry.pageref.isEmpty { row("Page", entry.pageref) }
                }
                SectionLabel(text: "Sizes")
                Grid(alignment: .leading, horizontalSpacing: Space.lg, verticalSpacing: Space.sm) {
                    row("Transferred", entry.sizeText)
                    row("Request body", HARFormat.bytes(entry.request.bodySize))
                    row("Response body", HARFormat.bytes(entry.response.bodySize))
                    row("Content", HARFormat.bytes(entry.response.content.size))
                }
                if let error = entry.error {
                    ExplanationCard(explanation: Explanation(
                        title: "The request failed",
                        body: error,
                        symbol: "exclamationmark.triangle"))
                }
            }
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var headers: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                headerSection("Request headers", headers: entry.request.headers)
                headerSection("Response headers", headers: entry.response.headers)
            }
            .padding(Space.lg)
        }
    }

    private func headerSection(_ title: String, headers: [HARHeader]) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack {
                SectionLabel(text: title)
                Spacer()
                Button {
                    let text = headers.map { "\($0.name): \($0.value)" }.joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
            if headers.isEmpty {
                Text("None")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leading, horizontalSpacing: Space.md, verticalSpacing: Space.xs) {
                    ForEach(headers) { header in
                        GridRow(alignment: .firstTextBaseline) {
                            Text(header.name)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 120, alignment: .leading)
                            Text(header.value)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
        .padding(Space.md)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var payload: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                if !entry.request.query.isEmpty {
                    SectionLabel(text: "Query string")
                    fieldGrid(entry.request.query)
                }
                if let post = entry.request.postData {
                    SectionLabel(text: "Post data")
                    Text(post.mimeType.isEmpty ? "No MIME type" : post.mimeType)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !post.text.isEmpty {
                        Text(post.text)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(Space.md)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    if !post.params.isEmpty {
                        fieldGrid(post.params)
                    }
                }
                if !entry.request.cookies.isEmpty {
                    SectionLabel(text: "Cookies")
                    Grid(alignment: .leading, horizontalSpacing: Space.md, verticalSpacing: Space.xs) {
                        ForEach(entry.request.cookies) { cookie in
                            GridRow {
                                Text(cookie.name).font(.caption).foregroundStyle(.secondary)
                                Text(cookie.value).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            }
                        }
                    }
                }
                if entry.request.query.isEmpty, entry.request.postData == nil, entry.request.cookies.isEmpty {
                    ContentUnavailableView("No request payload", systemImage: "tray")
                        .frame(maxWidth: .infinity, minHeight: 160)
                }
            }
            .padding(Space.lg)
        }
    }

    private func fieldGrid(_ fields: [HARField]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: Space.md, verticalSpacing: Space.xs) {
            ForEach(fields) { field in
                GridRow {
                    Text(field.name).font(.caption).foregroundStyle(.secondary)
                    Text(field.value).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }
            }
        }
    }

    private var response: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.sm) {
                Text(entry.response.content.mimeType.isEmpty ? "No MIME type" : entry.response.content.mimeType)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Text("·")
                Text(HARFormat.bytes(entry.response.content.size))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    _ = viewer.copyResponse(entry)
                } label: {
                    Label("Copy Body", systemImage: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .disabled(viewer.responseText(entry).isEmpty)
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)

            if viewer.responseIsBinary(entry) {
                ContentUnavailableView {
                    Label("Binary response", systemImage: "photo")
                } description: {
                    Text("\(entry.response.content.mimeType) · \(HARFormat.bytes(entry.response.content.size))")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let text = viewer.responseText(entry)
                if text.isEmpty {
                    ContentUnavailableView("No response body captured", systemImage: "doc")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    CodeTextView(text: text, format: viewer.responseFormat(entry),
                                 wrapLines: false, highlight: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(nsColor: .textBackgroundColor))
                }
            }
        }
    }

    private var timings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                SectionLabel(text: "Waterfall")
                HARWaterfall(timings: entry.timings, total: max(entry.time, entry.timings.total))
                Grid(alignment: .leading, horizontalSpacing: Space.lg, verticalSpacing: Space.xs) {
                    timingRow("Blocked", entry.timings.blocked, .gray)
                    timingRow("DNS", entry.timings.dns, .purple)
                    timingRow("Connect", entry.timings.connect, .blue)
                    timingRow("TLS", entry.timings.ssl, .teal)
                    timingRow("Send", entry.timings.send, .green)
                    timingRow("Wait", entry.timings.wait, .orange)
                    timingRow("Receive", entry.timings.receive, .red)
                    timingRow("Total", max(entry.time, entry.timings.total), .primary)
                }
            }
            .padding(Space.lg)
        }
    }

    private func timingRow(_ title: String, _ value: Double, _ color: Color) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            HStack(spacing: Space.xs) {
                Circle().fill(color).frame(width: 7, height: 7) // grid: ok, timing dot
                Text(title)
                    .font(.caption)
            }
            .frame(width: 100, alignment: .leading)
            Text(HARFormat.size(value))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private var actions: some View {
        HStack(spacing: Space.sm) {
            Menu {
                Button("Copy as cURL") {
                    viewer.copyCurl(entry)
                    model.banner = Banner(message: "Copied the request as a cURL command.", kind: .info)
                }
                Button("Copy Headers") {
                    viewer.copyHeaders(entry)
                    model.banner = Banner(message: "Copied the request and response headers.", kind: .info)
                }
                Button("Copy Response") {
                    if viewer.copyResponse(entry) {
                        model.banner = Banner(message: "Copied the response body.", kind: .info)
                    }
                }
                .disabled(viewer.responseText(entry).isEmpty)
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            .help("Copy the request as cURL, the headers, or the response body")

            Spacer()

            if let url = URL(string: entry.request.url) {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Label("Open URL", systemImage: "arrow.up.right.square")
                }
                .help("Open the request URL in the browser")
            }
        }
        .padding(Space.md)
    }

    private func row(_ name: String, _ value: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(name)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 96, alignment: .leading)
            Text(value.isEmpty ? "—" : value)
                .font(.callout)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct HARWaterfall: View {
    let timings: HARTimings
    let total: Double

    private struct Segment: Identifiable {
        var id: String
        var name: String
        var value: Double
        var color: Color
    }

    private var segments: [Segment] {
        [
            Segment(id: "blocked", name: "Blocked", value: timings.blocked, color: .gray),
            Segment(id: "dns", name: "DNS", value: timings.dns, color: .purple),
            Segment(id: "connect", name: "Connect", value: timings.connect, color: .blue),
            Segment(id: "ssl", name: "TLS", value: timings.ssl, color: .teal),
            Segment(id: "send", name: "Send", value: timings.send, color: .green),
            Segment(id: "wait", name: "Wait", value: timings.wait, color: .orange),
            Segment(id: "receive", name: "Receive", value: timings.receive, color: .red),
        ].filter { $0.value > 0 }
    }

    private var sum: Double {
        max(max(segments.map(\.value).reduce(0, +), total), 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            GeometryReader { proxy in
                HStack(spacing: 1) {
                    ForEach(segments) { segment in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(segment.color)
                            .frame(width: max(2, proxy.size.width * CGFloat(segment.value / sum)))
                    }
                }
            }
            .frame(height: 16)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 4, style: .continuous))

            HStack(spacing: Space.sm) {
                ForEach(segments) { segment in
                    HStack(spacing: Space.xs) {
                        Circle().fill(segment.color).frame(width: 6, height: 6) // grid: ok, legend dot
                        Text(segment.name)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(HARFormat.size(segment.value))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .lineLimit(1)
        }
    }
}

private extension HARStatusClass {
    var color: Color {
        switch self {
        case .success: .green
        case .redirect: .blue
        case .clientError: .orange
        case .serverError: .red
        case .error: .red
        }
    }
}
