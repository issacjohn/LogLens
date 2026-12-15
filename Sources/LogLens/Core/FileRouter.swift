import Foundation

/// The sidebar page a file opens in.
enum FileDestination: Equatable, Sendable {
    case archive, har, windows, data
}

/// Routes a file opened from Finder's Open With menu, the Dock, or a drop to
/// the page that can show it. Pure logic, so the self-test can check it.
enum FileRouter {
    static func destination(for url: URL, data: Data? = nil) -> FileDestination {
        let ext = url.pathExtension.lowercased()
        if ext == "logarchive" { return .archive }
        if ext == "evtx" { return .windows }
        if ext == "har" { return .har }
        // Text and log files belong to the text viewer even when their first
        // line starts with "[" or "<".
        if DataFormatter.isPlainTextExtension(ext) { return .data }
        if HARParser.looksLikeHAR(url: url, data: data) { return .har }
        if WindowsLogDetector.isWindowsLog(url: url, data: data) { return .windows }
        return .data
    }
}

extension FileDestination {
    /// The sidebar page that shows this kind of file.
    var title: String {
        switch self {
        case .archive: "History"
        case .har: "HAR"
        case .windows: "Windows Events"
        case .data: "Text, XML & JSON"
        }
    }
}
