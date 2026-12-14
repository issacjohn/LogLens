import AppKit
import Observation
import UniformTypeIdentifiers

/// State for the XML/JSON viewer page. Reading and formatting run off the
/// main actor; the page only receives the finished document.
@Observable
@MainActor
final class DataViewerModel {
    var document: DataDocument?
    var displayName = ""
    var sourceURL: URL?
    var isLoading = false
    var error: String?
    var showRaw = false
    var wrapLines = false
    var highlight = true
    var isSample = false

    @ObservationIgnored private var loadTask: Task<Void, Never>?

    var text: String {
        guard let document else { return "" }
        return showRaw ? document.raw : document.pretty
    }

    var canShowRaw: Bool {
        guard let document else { return false }
        return document.raw != document.pretty
    }

    var format: DataFormat? { document?.format }

    var formatTitle: String { document?.format.title ?? "—" }

    var byteText: String {
        guard let document else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(document.bytes), countStyle: .file)
    }

    var lineText: String {
        guard let document else { return "—" }
        return "\(document.lineCount.formatted()) lines"
    }

    func load(_ url: URL) {
        loadTask?.cancel()
        isLoading = true
        error = nil
        showRaw = false
        isSample = false
        displayName = url.lastPathComponent
        sourceURL = url
        document = nil

        loadTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> (DataDocument?, String?) in
                do {
                    let data = try Data(contentsOf: url, options: .mappedIfSafe)
                    return (DataFormatter.document(data: data, url: url), nil)
                } catch {
                    return (nil, error.localizedDescription)
                }
            }.value
            guard let self, !Task.isCancelled else { return }
            if let document = result.0 {
                self.document = document
                self.error = nil
            } else {
                self.document = nil
                self.error = result.1 ?? "Could not read the file."
            }
            self.isLoading = false
        }
    }

    func loadSample() {
        let data = Data(DemoData.sampleJSON.utf8)
        let url = URL(fileURLWithPath: "ZeroTrustSample.json")
        document = DataFormatter.document(data: data, url: url)
        displayName = "ZeroTrustSample.json"
        sourceURL = nil
        isSample = true
        showRaw = false
        error = nil
    }

    func clear() {
        loadTask?.cancel()
        document = nil
        displayName = ""
        sourceURL = nil
        error = nil
        isLoading = false
        showRaw = false
        isSample = false
    }

    func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Returns an error message when the save fails, nil when it was written
    /// or the panel was cancelled.
    func saveCopy() -> String? {
        guard document != nil else { return nil }
        let panel = NSSavePanel()
        panel.title = "Save a Copy"
        let base = (displayName as NSString).deletingPathExtension
        panel.nameFieldStringValue = "\(base.isEmpty ? "data" : base)-\(showRaw ? "raw" : "formatted").\(format?.fileExtension ?? "txt")"
        panel.allowedContentTypes = [.json, .xml, .plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return nil
        } catch {
            return "Could not save the copy: \(error.localizedDescription)"
        }
    }
}
