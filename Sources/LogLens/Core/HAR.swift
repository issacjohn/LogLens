import Foundation

struct HARHeader: Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var value: String
}

struct HARField: Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var value: String
}

struct HARCookie: Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var value: String
    var path: String
    var domain: String
    var expires: String
    var httpOnly: Bool
    var secure: Bool
}

struct HARPostData: Hashable, Sendable {
    var mimeType: String
    var text: String
    var params: [HARField]
}

struct HARContent: Hashable, Sendable {
    var size: Int
    var mimeType: String
    var text: String?
    var encoding: String
}

struct HARRequest: Hashable, Sendable {
    var method: String
    var url: String
    var httpVersion: String
    var headers: [HARHeader]
    var query: [HARField]
    var cookies: [HARCookie]
    var postData: HARPostData?
    var headersSize: Int
    var bodySize: Int
}

struct HARResponse: Hashable, Sendable {
    var status: Int
    var statusText: String
    var httpVersion: String
    var headers: [HARHeader]
    var cookies: [HARCookie]
    var content: HARContent
    var redirectURL: String
    var headersSize: Int
    var bodySize: Int
}

struct HARTimings: Hashable, Sendable {
    var blocked: Double
    var dns: Double
    var connect: Double
    var ssl: Double
    var send: Double
    var wait: Double
    var receive: Double

    var total: Double {
        [blocked, dns, connect, ssl, send, wait, receive]
            .map { max(0, $0) }
            .reduce(0, +)
    }
}

struct HAREntry: Identifiable, Hashable, Sendable {
    var id: Int
    var started: Date
    var time: Double
    var request: HARRequest
    var response: HARResponse
    var timings: HARTimings
    var serverIPAddress: String
    var connection: String
    var pageref: String
    var resourceType: String
    var priority: String
    var transferSize: Int?
    var error: String?

    var kind: HARResourceKind {
        HARResourceKind.derive(resourceType: resourceType, url: request.url, mime: response.content.mimeType)
    }

    var statusClass: HARStatusClass {
        if let error, !error.isEmpty { return .error }
        switch response.status {
        case 200..<300: return .success
        case 300..<400: return .redirect
        case 400..<500: return .clientError
        case 500..<600: return .serverError
        default: return .error
        }
    }

    var durationText: String {
        HARFormat.duration(max(time, timings.total))
    }

    var sizeText: String {
        let bytes = transferSize ?? (response.bodySize >= 0 ? response.bodySize : response.content.size)
        return HARFormat.bytes(bytes)
    }

    var displayURL: String {
        guard let components = URLComponents(string: request.url), let host = components.host else {
            return request.url
        }
        let path = components.path.isEmpty ? "/" : components.path
        return host + path + (components.query.map { "?\($0)" } ?? "")
    }
}

struct HARPage: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var started: Date?
}

struct HARArchive: Sendable {
    var version: String
    var creator: String
    var pages: [HARPage]
    var entries: [HAREntry]
    var bytes: Int
    var truncated: Bool
}

struct HARSummary: Sendable {
    var count: Int
    var transferred: Int
    var success: Int
    var redirect: Int
    var clientError: Int
    var serverError: Int
    var errors: Int
    var span: Double
}

enum HARStatusClass: String, Sendable {
    case success, redirect, clientError, serverError, error

    var title: String {
        switch self {
        case .success: "2xx"
        case .redirect: "3xx"
        case .clientError: "4xx"
        case .serverError: "5xx"
        case .error: "Error"
        }
    }
}

enum HARResourceKind: String, CaseIterable, Identifiable, Sendable {
    var id: String { rawValue }
    case document, stylesheet, script, image, font, xhr, fetch, websocket, media, manifest, other

    var title: String {
        switch self {
        case .document: "Document"
        case .stylesheet: "CSS"
        case .script: "JS"
        case .image: "Image"
        case .font: "Font"
        case .xhr: "XHR"
        case .fetch: "Fetch"
        case .websocket: "WebSocket"
        case .media: "Media"
        case .manifest: "Manifest"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .document: "doc.text"
        case .stylesheet: "paintbrush"
        case .script: "curlybraces"
        case .image: "photo"
        case .font: "textformat"
        case .xhr, .fetch: "arrow.left.arrow.right"
        case .websocket: "bolt.horizontal"
        case .media: "play.rectangle"
        case .manifest: "list.bullet.rectangle"
        case .other: "questionmark.square"
        }
    }

    static func derive(resourceType: String, url: String, mime: String) -> HARResourceKind {
        switch resourceType.lowercased() {
        case "document": return .document
        case "stylesheet": return .stylesheet
        case "script": return .script
        case "image": return .image
        case "font": return .font
        case "xhr": return .xhr
        case "fetch": return .fetch
        case "websocket": return .websocket
        case "media": return .media
        case "manifest": return .manifest
        default: break
        }
        let mime = mime.lowercased()
        if mime.contains("json") || mime.contains("xml") { return .xhr }
        if mime.contains("javascript") { return .script }
        if mime.contains("css") { return .stylesheet }
        if mime.hasPrefix("image/") { return .image }
        if mime.hasPrefix("font/") || mime.contains("woff") { return .font }
        if mime.hasPrefix("video/") || mime.hasPrefix("audio/") { return .media }
        if mime.contains("html") { return .document }
        let path = URLComponents(string: url)?.path.lowercased() ?? ""
        if path.hasSuffix(".js") { return .script }
        if path.hasSuffix(".css") { return .stylesheet }
        if [".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg", ".avif"].contains(where: path.hasSuffix) {
            return .image
        }
        return .other
    }
}

enum HARFormat {
    static func bytes(_ value: Int) -> String {
        guard value >= 0 else { return "—" }
        guard value > 0 else { return "0 bytes" }
        return ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .file)
    }

    static func duration(_ milliseconds: Double) -> String {
        guard milliseconds.isFinite, milliseconds >= 0 else { return "—" }
        if milliseconds < 1_000 { return "\(Int(milliseconds.rounded())) ms" }
        return String(format: "%.2f s", milliseconds / 1_000)
    }

    static func size(_ value: Double?) -> String {
        guard let value, value >= 0 else { return "—" }
        return "\(Int(value.rounded())) ms"
    }
}

enum HARParser {
    static let maximumEntries = 20_000
    static let maximumBodyCharacters = 2_000_000

    static func looksLikeHAR(url: URL, data: Data? = nil) -> Bool {
        if url.pathExtension.lowercased() == "har" { return true }
        guard let payload = data ?? readPrefix(of: url, limit: 128 * 1024),
              let root = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let log = root["log"] as? [String: Any] else { return false }
        return log["entries"] is [[String: Any]]
    }

    static func parse(data: Data, url: URL) throws -> HARArchive {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let log = root["log"] as? [String: Any],
              let rawEntries = log["entries"] as? [[String: Any]] else {
            throw HARError.invalid
        }
        let version = string(log["version"]).ifEmpty("1.2")
        let creatorName = (log["creator"] as? [String: Any]).map { string($0["name"]) } ?? ""
        let creator = creatorName.isEmpty ? "Unknown" : creatorName
        let pages = (log["pages"] as? [[String: Any]] ?? []).compactMap { page -> HARPage? in
            let id = string(page["id"])
            guard !id.isEmpty else { return nil }
            return HARPage(id: id, title: string(page["title"]).ifEmpty(id),
                           started: LogDateParser.date(from: string(page["startedDateTime"])))
        }

        var entries: [HAREntry] = []
        for (index, raw) in rawEntries.prefix(maximumEntries).enumerated() {
            if let entry = parseEntry(raw, index: index) { entries.append(entry) }
        }
        guard !entries.isEmpty else { throw HARError.empty }
        return HARArchive(version: version, creator: creator, pages: pages,
                          entries: entries, bytes: data.count,
                          truncated: rawEntries.count > maximumEntries)
    }

    static func parseEntry(_ raw: [String: Any], index: Int) -> HAREntry? {
        guard let requestRaw = raw["request"] as? [String: Any],
              let responseRaw = raw["response"] as? [String: Any] else { return nil }
        let request = parseRequest(requestRaw)
        let response = parseResponse(responseRaw)
        let timingsRaw = raw["timings"] as? [String: Any] ?? [:]
        let timings = HARTimings(
            blocked: number(timingsRaw["blocked"]),
            dns: number(timingsRaw["dns"]),
            connect: number(timingsRaw["connect"]),
            ssl: number(timingsRaw["ssl"]),
            send: number(timingsRaw["send"]),
            wait: number(timingsRaw["wait"]),
            receive: number(timingsRaw["receive"]))

        let errorText = string(raw["_error"])
        return HAREntry(
            id: index,
            started: LogDateParser.date(from: string(raw["startedDateTime"])) ?? .distantPast,
            time: number(raw["time"]),
            request: request,
            response: response,
            timings: timings,
            serverIPAddress: string(raw["serverIPAddress"]),
            connection: string(raw["connection"]),
            pageref: string(raw["pageref"]),
            resourceType: string(raw["_resourceType"]),
            priority: string(raw["_priority"]),
            transferSize: integer(raw["_transferSize"]) ?? integer(raw["transferSize"]),
            error: errorText.isEmpty ? nil : errorText)
    }

    private static func parseRequest(_ raw: [String: Any]) -> HARRequest {
        HARRequest(
            method: string(raw["method"]).ifEmpty("GET"),
            url: string(raw["url"]),
            httpVersion: string(raw["httpVersion"]),
            headers: parseHeaders(raw["headers"]),
            query: parseFields(raw["queryString"]),
            cookies: parseCookies(raw["cookies"]),
            postData: parsePostData(raw["postData"]),
            headersSize: integer(raw["headersSize"]) ?? -1,
            bodySize: integer(raw["bodySize"]) ?? -1)
    }

    private static func parseResponse(_ raw: [String: Any]) -> HARResponse {
        HARResponse(
            status: integer(raw["status"]) ?? 0,
            statusText: string(raw["statusText"]),
            httpVersion: string(raw["httpVersion"]),
            headers: parseHeaders(raw["headers"]),
            cookies: parseCookies(raw["cookies"]),
            content: parseContent(raw["content"]),
            redirectURL: string(raw["redirectURL"]),
            headersSize: integer(raw["headersSize"]) ?? -1,
            bodySize: integer(raw["bodySize"]) ?? -1)
    }

    private static func parseContent(_ any: Any?) -> HARContent {
        let raw = any as? [String: Any] ?? [:]
        let encoding = string(raw["encoding"])
        var text: String? = nil
        if let rawText = raw["text"] as? String {
            if encoding == "base64" {
                if let data = Data(base64Encoded: rawText), let decoded = String(data: data, encoding: .utf8) {
                    text = String(decoded.prefix(maximumBodyCharacters))
                }
            } else {
                text = String(rawText.prefix(maximumBodyCharacters))
            }
        }
        return HARContent(size: integer(raw["size"]) ?? -1,
                          mimeType: string(raw["mimeType"]),
                          text: text,
                          encoding: encoding)
    }

    private static func parseHeaders(_ any: Any?) -> [HARHeader] {
        (any as? [[String: Any]] ?? []).compactMap { item in
            let name = string(item["name"])
            guard !name.isEmpty else { return nil }
            return HARHeader(name: name, value: string(item["value"]))
        }
    }

    private static func parseFields(_ any: Any?) -> [HARField] {
        (any as? [[String: Any]] ?? []).compactMap { item in
            let name = string(item["name"])
            guard !name.isEmpty else { return nil }
            return HARField(name: name, value: string(item["value"]))
        }
    }

    private static func parseCookies(_ any: Any?) -> [HARCookie] {
        (any as? [[String: Any]] ?? []).compactMap { item in
            let name = string(item["name"])
            guard !name.isEmpty else { return nil }
            return HARCookie(name: name, value: string(item["value"]),
                             path: string(item["path"]), domain: string(item["domain"]),
                             expires: string(item["expires"]),
                             httpOnly: item["httpOnly"] as? Bool ?? false,
                             secure: item["secure"] as? Bool ?? false)
        }
    }

    private static func parsePostData(_ any: Any?) -> HARPostData? {
        guard let raw = any as? [String: Any] else { return nil }
        return HARPostData(mimeType: string(raw["mimeType"]),
                           text: String(string(raw["text"]).prefix(maximumBodyCharacters)),
                           params: parseFields(raw["params"]))
    }

    private static func string(_ any: Any?) -> String {
        switch any {
        case let value as String: return value
        case let value as NSNumber: return value.stringValue
        default: return ""
        }
    }

    private static func integer(_ any: Any?) -> Int? {
        switch any {
        case let value as NSNumber: return value.intValue
        case let value as String: return Int(value)
        default: return nil
        }
    }

    private static func number(_ any: Any?) -> Double {
        switch any {
        case let value as NSNumber: return value.doubleValue
        case let value as String: return Double(value) ?? -1
        default: return -1
        }
    }

    private static func readPrefix(of url: URL, limit: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: limit)
    }
}

enum HARError: LocalizedError {
    case invalid
    case empty

    var errorDescription: String? {
        switch self {
        case .invalid: "This is not a valid HAR file."
        case .empty: "The HAR file has no requests."
        }
    }
}

extension HARArchive {
    var summary: HARSummary {
        var success = 0, redirect = 0, client = 0, server = 0, errors = 0
        var transferred = 0
        var earliest = Date.distantFuture
        var latest = Date.distantPast
        for entry in entries {
            switch entry.statusClass {
            case .success: success += 1
            case .redirect: redirect += 1
            case .clientError: client += 1
            case .serverError: server += 1
            case .error: errors += 1
            }
            let size = entry.transferSize ?? (entry.response.bodySize >= 0 ? entry.response.bodySize : max(0, entry.response.content.size))
            transferred += max(0, size)
            earliest = min(earliest, entry.started)
            latest = max(latest, entry.started.addingTimeInterval(max(0, entry.time) / 1_000))
        }
        return HARSummary(count: entries.count, transferred: transferred,
                          success: success, redirect: redirect, clientError: client,
                          serverError: server, errors: errors,
                          span: earliest <= latest ? latest.timeIntervalSince(earliest) : 0)
    }
}

