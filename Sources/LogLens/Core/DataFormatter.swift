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

/// Pretty-prints JSON and XML for the in-app viewer and reads plain text and
/// log files. Pure logic, so it can be tested without the UI.
enum DataFormatter {
    /// Parsing beyond this is not useful in a viewer and risks a stall.
    static let maximumParseBytes = 10 * 1024 * 1024
    /// The formatted text is capped separately from the raw preview.
    static let maximumFormattedBytes = 6 * 1024 * 1024
    static let maximumRawBytes = 4 * 1024 * 1024
    static let maximumJSONLines = 20_000

    /// Files that are text by name. A log that starts with "[2026-12-15 …]"
    /// or "<134>" is still a log, not JSON or XML.
    static let plainTextExtensions: Set<String> = [
        "log", "txt", "text", "out", "err", "trace", "console", "audit",
        "md", "markdown", "tsv", "yaml", "yml", "conf", "cfg", "ini",
    ]

    static func isPlainTextExtension(_ ext: String) -> Bool {
        plainTextExtensions.contains(ext.lowercased())
    }

    static func format(for url: URL, data: Data) -> DataFormat {
        let ext = url.pathExtension.lowercased()
        if ["json", "jsonl", "ndjson", "har"].contains(ext) { return .json }
        if ["xml", "plist", "svg"].contains(ext) { return .xml }
        if isPlainTextExtension(ext) { return .text }

        // Unknown extension: only claim JSON or XML when the file really parses.
        let parseData = Data(data.prefix(maximumParseBytes))
        let head = decodeText(Data(parseData.prefix(4_096)))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if head.hasPrefix("{") || head.hasPrefix("[") {
            if looksLikeJSON(parseData) { return .json }
        }
        if head.hasPrefix("<") {
            if (try? XMLDocument(data: parseData, options: .nodePreserveAll)) != nil { return .xml }
        }
        return .text
    }

    static func document(data: Data, url: URL) -> DataDocument {
        let format = format(for: url, data: data)
        let bytes = data.count
        var truncated = bytes > maximumParseBytes
        let parseData = Data(data.prefix(maximumParseBytes))
        let raw = preview(Data(data.prefix(maximumRawBytes)), truncated: bytes > maximumRawBytes)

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
            } else if url.pathExtension.lowercased() == "plist",
                      let formatted = plistAsXML(parseData) {
                pretty = formatted
            }
        case .text:
            pretty = normalizePlainText(raw)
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
        let text = decodeText(data)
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

    /// Binary property lists are unreadable as text; show them as XML plists.
    private static func plistAsXML(_ data: Data) -> String? {
        guard let list = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let xml = try? PropertyListSerialization.data(fromPropertyList: list, format: .xml, options: 0) else {
            return nil
        }
        return prettyXML(xml) ?? String(data: xml, encoding: .utf8)
    }

    /// Decodes UTF-8, UTF-16, and UTF-32 text, honoring a byte-order mark.
    /// Windows logs exported from PowerShell are often UTF-16.
    static func decodeText(_ data: Data) -> String {
        let bom = [UInt8](data.prefix(4))
        if bom.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(decoding: data.dropFirst(3), as: UTF8.self)
        }
        let encodings: [([UInt8], Int, String.Encoding)] = [
            ([0xFF, 0xFE, 0x00, 0x00], 4, .utf32LittleEndian),
            ([0x00, 0x00, 0xFE, 0xFF], 4, .utf32BigEndian),
            ([0xFF, 0xFE], 2, .utf16LittleEndian),
            ([0xFE, 0xFF], 2, .utf16BigEndian),
        ]
        for (prefix, drop, encoding) in encodings where bom.starts(with: prefix) {
            if let text = decode(data, as: encoding, drop: drop) { return text }
        }
        if let text = String(data: data, encoding: .utf8) {
            return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        }
        return String(decoding: data, as: UTF8.self)
    }

    private static func decode(_ data: Data, as encoding: String.Encoding, drop: Int) -> String? {
        var slice = data.dropFirst(drop)
        for _ in 0..<4 {
            if let text = String(data: Data(slice), encoding: encoding) {
                return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
            }
            guard !slice.isEmpty else { break }
            slice = slice.dropLast()
        }
        return nil
    }

    private static func normalizePlainText(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    private static func looksLikeJSON(_ data: Data) -> Bool {
        if (try? JSONSerialization.jsonObject(with: data)) != nil { return true }
        let head = decodeText(Data(data.prefix(64 * 1024)))
        guard let line = head.split(separator: "\n", omittingEmptySubsequences: true).first else { return false }
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{") || trimmed.hasPrefix("[") else { return false }
        return (try? JSONSerialization.jsonObject(with: Data(trimmed.utf8))) != nil
    }

    private static func preview(_ data: Data, truncated: Bool) -> String {
        var text = decodeText(data)
        if truncated { text += "\n\n… preview truncated …" }
        return text
    }
}

/// Decides whether a file is an Event Viewer export or a generic document.
struct WindowsLogDetector {
    static func isWindowsLog(url: URL, data: Data? = nil) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext == "evtx" || ext == "csv" { return true }
        if DataFormatter.isPlainTextExtension(ext) { return false }
        let payload = data ?? readPrefix(of: url, limit: 128 * 1024)
        guard let payload else { return false }
        let text = String(decoding: payload, as: UTF8.self)

        switch ext {
        case "xml":
            return isEventViewerXML(text)
        case "json", "jsonl", "ndjson":
            return isEventViewerJSON(text)
        default:
            return isEventViewerXML(text) || isEventViewerJSON(text)
        }
    }

    /// Event Viewer XML is `<Events><Event>…`, or a single `<Event>` in the
    /// Microsoft event namespace. Other XML logs stay in the viewer.
    private static func isEventViewerXML(_ text: String) -> Bool {
        if text.contains("<Events") && text.contains("<Event") { return true }
        return text.contains("schemas.microsoft.com/win/2004/08/events/event")
    }

    /// Windows event JSON has an `Event`/`System` object, an `evtx_dump`
    /// record, or a Winlogbeat `winlog` object. Generic JSON with an `event`
    /// field is a normal JSON document, not an Event Viewer export.
    private static func isEventViewerJSON(_ text: String) -> Bool {
        if text.range(of: #""Event"\s*:\s*\{\s*"System""#, options: .regularExpression) != nil {
            return true
        }
        let lower = text.lowercased()
        if (lower.contains("\"winlog\"") && (lower.contains("\"event_id\"") || lower.contains("\"provider_name\""))) {
            return true
        }
        if lower.contains("\"system\"") && lower.contains("\"eventid\"")
            && (lower.contains("\"timecreated\"") || lower.contains("\"provider\"")) {
            return true
        }
        return false
    }

    private static func readPrefix(of url: URL, limit: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: limit)
    }
}
