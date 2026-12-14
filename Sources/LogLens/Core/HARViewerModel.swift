import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

enum HARStatusFilter: String, CaseIterable, Identifiable, Sendable {
    case all, success, redirect, clientError, serverError, errors

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All statuses"
        case .success: "2xx Success"
        case .redirect: "3xx Redirect"
        case .clientError: "4xx Client error"
        case .serverError: "5xx Server error"
        case .errors: "Errors only"
        }
    }

    func matches(_ entry: HAREntry) -> Bool {
        switch self {
        case .all: true
        case .success: entry.statusClass == .success
        case .redirect: entry.statusClass == .redirect
        case .clientError: entry.statusClass == .clientError
        case .serverError: entry.statusClass == .serverError
        case .errors: entry.statusClass == .error
        }
    }
}

enum HARSort: String, CaseIterable, Identifiable, Sendable {
    case started, slowest, largest, status

    var id: String { rawValue }

    var title: String {
        switch self {
        case .started: "Time"
        case .slowest: "Slowest"
        case .largest: "Largest"
        case .status: "Status"
        }
    }
}

@Observable
@MainActor
final class HARViewerModel {
    var archive: HARArchive?
    var displayName = ""
    var sourceURL: URL?
    var isLoading = false
    var error: String?
    var selectedID: Int?
    var searchText = ""
    var statusFilter: HARStatusFilter = .all
    var kindFilter: HARResourceKind?
    var sort: HARSort = .started
    var isSample = false

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var filterCache: (HARFilterKey, [HAREntry])?

    private struct HARFilterKey: Equatable {
        var text: String
        var status: HARStatusFilter
        var kind: HARResourceKind?
        var sort: HARSort
        var count: Int
    }

    var entries: [HAREntry] {
        guard let archive else { return [] }
        let key = HARFilterKey(text: searchText, status: statusFilter,
                               kind: kindFilter, sort: sort, count: archive.entries.count)
        if let cache = filterCache, cache.0 == key { return cache.1 }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var filtered = archive.entries.filter { entry in
            guard statusFilter.matches(entry) else { return false }
            if let kindFilter, entry.kind != kindFilter { return false }
            guard !query.isEmpty else { return true }
            if entry.request.url.lowercased().contains(query) { return true }
            if entry.request.method.lowercased().contains(query) { return true }
            if String(entry.response.status).contains(query) { return true }
            if entry.kind.title.lowercased().contains(query) { return true }
            if entry.serverIPAddress.lowercased().contains(query) { return true }
            if entry.request.headers.contains(where: {
                $0.name.lowercased().contains(query) || $0.value.lowercased().contains(query)
            }) { return true }
            if entry.response.headers.contains(where: {
                $0.name.lowercased().contains(query) || $0.value.lowercased().contains(query)
            }) { return true }
            return false
        }
        switch sort {
        case .started:
            filtered.sort { $0.started < $1.started }
        case .slowest:
            filtered.sort { $0.time > $1.time }
        case .largest:
            filtered.sort { size($0) > size($1) }
        case .status:
            filtered.sort { statusRank($0) > statusRank($1) }
        }
        filterCache = (key, filtered)
        return filtered
    }

    var selectedEntry: HAREntry? {
        entries.first { $0.id == selectedID }
    }

    var summary: HARSummary? { archive?.summary }

    var bytesText: String {
        guard let archive else { return "—" }
        return HARFormat.bytes(archive.bytes)
    }

    func load(_ url: URL) {
        loadTask?.cancel()
        isLoading = true
        error = nil
        archive = nil
        selectedID = nil
        sourceURL = url
        displayName = url.lastPathComponent
        isSample = false
        searchText = ""
        statusFilter = .all
        kindFilter = nil
        sort = .started
        filterCache = nil

        loadTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> (HARArchive?, String?) in
                do {
                    let data = try Data(contentsOf: url, options: .mappedIfSafe)
                    return (try HARParser.parse(data: data, url: url), nil)
                } catch {
                    return (nil, error.localizedDescription)
                }
            }.value
            guard let self, !Task.isCancelled else { return }
            if let archive = result.0 {
                self.archive = archive
                self.selectedID = archive.entries.first?.id
                self.error = nil
            } else {
                self.archive = nil
                self.error = result.1 ?? "Could not read the HAR file."
            }
            self.isLoading = false
        }
    }

    func loadSample() {
        let data = Data(DemoData.sampleHAR.utf8)
        if let archive = try? HARParser.parse(data: data, url: URL(fileURLWithPath: "example.har")) {
            self.archive = archive
            displayName = "example.har"
            sourceURL = nil
            selectedID = archive.entries.first?.id
            isSample = true
            error = nil
            showFirstEntryTab()
        }
    }

    func clear() {
        loadTask?.cancel()
        archive = nil
        displayName = ""
        sourceURL = nil
        error = nil
        isLoading = false
        selectedID = nil
        filterCache = nil
        isSample = false
    }

    func ensureSelection() {
        guard let archive else { return }
        if !entries.contains(where: { $0.id == selectedID }) {
            selectedID = entries.first?.id
        }
        _ = archive
    }

    func copyCurl(_ entry: HAREntry) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(curl(for: entry), forType: .string)
    }

    func copyHeaders(_ entry: HAREntry) {
        var lines = ["Request:"]
        lines += entry.request.headers.map { "\($0.name): \($0.value)" }
        lines.append("")
        lines.append("Response:")
        lines += entry.response.headers.map { "\($0.name): \($0.value)" }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }

    @discardableResult
    func copyResponse(_ entry: HAREntry) -> Bool {
        let text = responseText(entry)
        guard !text.isEmpty else { return false }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        return true
    }

    func responseText(_ entry: HAREntry) -> String {
        guard let text = entry.response.content.text, !text.isEmpty else { return "" }
        let mime = entry.response.content.mimeType.lowercased()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if mime.contains("json") || trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            if let pretty = DataFormatter.prettyJSON(Data(text.utf8),
                                                     url: URL(fileURLWithPath: "response.json")) {
                return pretty.text
            }
        }
        if mime.contains("xml") || trimmed.hasPrefix("<") {
            if let pretty = DataFormatter.prettyXML(Data(text.utf8)) {
                return pretty
            }
        }
        return text
    }

    func responseFormat(_ entry: HAREntry) -> DataFormat {
        let mime = entry.response.content.mimeType.lowercased()
        if mime.contains("json") { return .json }
        if mime.contains("xml") { return .xml }
        let trimmed = (entry.response.content.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") { return .json }
        if trimmed.hasPrefix("<") { return .xml }
        return .text
    }

    func responseIsBinary(_ entry: HAREntry) -> Bool {
        entry.response.content.text == nil && (entry.response.content.size > 0 || entry.response.bodySize > 0)
    }

    private func curl(for entry: HAREntry) -> String {
        var lines = ["curl -X \(shellQuote(entry.request.method))"]
        for header in entry.request.headers {
            lines.append("  -H \(shellQuote("\(header.name): \(header.value)"))")
        }
        if let post = entry.request.postData, !post.text.isEmpty {
            lines.append("  --data-raw \(shellQuote(post.text))")
        } else if let params = entry.request.postData?.params, !params.isEmpty {
            let body = params.map { "\($0.name)=\($0.value)" }.joined(separator: "&")
            lines.append("  --data-raw \(shellQuote(body))")
        }
        lines.append("  \(shellQuote(entry.request.url))")
        return lines.joined(separator: " \\\n")
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func size(_ entry: HAREntry) -> Int {
        entry.transferSize ?? (entry.response.bodySize >= 0 ? entry.response.bodySize : entry.response.content.size)
    }

    private func statusRank(_ entry: HAREntry) -> Int {
        switch entry.statusClass {
        case .success: 1
        case .redirect: 2
        case .clientError: 3
        case .serverError: 4
        case .error: 5
        }
    }

    private func showFirstEntryTab() {
        // The detail view owns its tab; this is only a hint for snapshots.
        selectedID = archive?.entries.first?.id
    }
}
