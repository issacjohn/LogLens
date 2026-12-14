import Foundation

enum DataFormat: String, Sendable {
    case json, xml, text

    var title: String {
        switch self {
        case .json: "JSON"
        case .xml: "XML"
        case .text: "Text"
        }
    }

    var fileExtension: String {
        switch self {
        case .json: "json"
        case .xml: "xml"
        case .text: "txt"
        }
    }
}

struct DataDocument: Sendable {
    var format: DataFormat
    var pretty: String
    var raw: String
    var truncated: Bool
    var bytes: Int
    var lineCount: Int
}

/// Pretty-prints JSON and XML for the in-app viewer. Pure logic, so it can
/// be tested without the UI.
enum DataFormatter {
    /// Parsing beyond this is not useful in a viewer and risks a stall.
    static let maximumParseBytes = 10 * 1024 * 1024
    /// The formatted text is capped separately from the raw preview.
    static let maximumFormattedBytes = 6 * 1024 * 1024
    static let maximumRawBytes = 4 * 1024 * 1024
    static let maximumJSONLines = 20_000

    static func format(for url: URL, data: Data) -> DataFormat {
        let ext = url.pathExtension.lowercased()
        if ["json", "jsonl", "ndjson"].contains(ext) { return .json }
        if ["xml", "plist", "svg"].contains(ext) { return .xml }
        let head = String(decoding: data.prefix(4_096), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if head.hasPrefix("{") || head.hasPrefix("[") { return .json }
        if head.hasPrefix("<") { return .xml }
        return .text
    }

    static func document(data: Data, url: URL) -> DataDocument {
        let format = format(for: url, data: data)
        let bytes = data.count
        var truncated = bytes > maximumParseBytes
        let parseData = Data(data.prefix(maximumParseBytes))
        let raw = preview(data.prefix(maximumRawBytes), truncated: bytes > maximumRawBytes)

        var pretty = raw
        switch format {
        case .json:
            if let formatted = prettyJSON(parseData, url: url) {
                pretty = formatted.text
                truncated = truncated || formatted.truncated
            }
        case .xml:
            if let formatted = prettyXML(parseData) {
                pretty = formatted
            }
        case .text:
            break
        }

        if pretty.utf8.count > maximumFormattedBytes {
            pretty = preview(Data(pretty.utf8.prefix(maximumFormattedBytes)), truncated: true)
            truncated = true
        }

        return DataDocument(format: format,
                            pretty: pretty,
                            raw: raw,
                            truncated: truncated,
                            bytes: bytes,
                            lineCount: pretty.split(separator: "\n", omittingEmptySubsequences: false).count)
    }

    static func prettyJSON(_ data: Data, url: URL) -> (text: String, truncated: Bool)? {
        let text = String(decoding: data, as: UTF8.self)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let nonEmpty = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }

        // JSON Lines: every line is a complete value.
        if ["jsonl", "ndjson"].contains(url.pathExtension.lowercased()) || nonEmpty.count > 1 {
            var parts: [String] = []
            var valid = 0
            var truncated = false
            for line in nonEmpty.prefix(maximumJSONLines) {
                guard let lineData = line.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: lineData),
                      let pretty = prettyObject(object) else {
                    parts.append(String(line))
                    continue
                }
                valid += 1
                parts.append(pretty)
            }
            if nonEmpty.count > maximumJSONLines { truncated = true }
            if valid > 0 {
                return (parts.joined(separator: "\n\n"), truncated)
            }
        }

        guard let object = try? JSONSerialization.jsonObject(with: data),
              let pretty = prettyObject(object) else { return nil }
        return (pretty, false)
    }

    private static func prettyObject(_ object: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(
                withJSONObject: object,
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8) else { return nil }
        return text
    }

    static func prettyXML(_ data: Data) -> String? {
        guard let document = try? XMLDocument(data: data, options: .nodePreserveAll) else { return nil }
        let output = document.xmlData(options: .nodePrettyPrint.union(.nodePreserveAll))
        return String(data: output, encoding: .utf8)
    }

    private static func preview(_ data: Data, truncated: Bool) -> String {
        var text = String(decoding: data, as: UTF8.self)
        if truncated { text += "\n\n… preview truncated …" }
        return text
    }
}

/// Decides whether a file is an Event Viewer export or a generic document.
struct WindowsLogDetector {
    static func isWindowsLog(url: URL, data: Data? = nil) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext == "evtx" || ext == "csv" { return true }
        let payload = data ?? readPrefix(of: url, limit: 128 * 1024)
        guard let payload else { return false }
        let text = String(decoding: payload, as: UTF8.self).lowercased()

        switch ext {
        case "xml":
            return text.contains("<events") && text.contains("<event")
        case "json", "jsonl", "ndjson":
            return text.contains("\"event\"") || text.contains("\"winlog\"")
        case "log", "txt", "md":
            return false
        default:
            return text.contains("<events") && text.contains("<event")
        }
    }

    private static func readPrefix(of url: URL, limit: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: limit)
    }
}
