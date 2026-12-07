import Foundation

struct WindowsImportResult: Sendable {
    var events: [LogEvent]
    var format: String
    var truncated: Bool
}

enum WindowsImportError: LocalizedError {
    case unreadable(String)
    case unsupported(String)
    case parserMissing
    case parserFailed(String)
    case empty

    var errorDescription: String? {
        switch self {
        case .unreadable(let name): "Could not read \(name)."
        case .unsupported(let ext): "LogLens does not read .\(ext) files. Use .evtx, an XML export, a CSV export, or JSON."
        case .parserMissing: "The Windows log parser is missing from the app bundle. Reinstall LogLens with build.sh."
        case .parserFailed(let message): "The Windows log parser stopped: \(message)"
        case .empty: "No events were found in this file."
        }
    }
}

/// Finds the bundled `evtx_dump` helper that parses Windows .evtx files.
enum EVTXTool {
    static var executableURL: URL? {
        if let bundled = Bundle.main.url(forResource: "evtx_dump", withExtension: nil),
           FileManager.default.isExecutableFile(atPath: bundled.path) {
            return bundled
        }
        if let override = ProcessInfo.processInfo.environment["EVTX_DUMP"], !override.isEmpty,
           FileManager.default.isExecutableFile(atPath: override) {
            return URL(fileURLWithPath: override)
        }
        for path in ["/opt/homebrew/bin/evtx_dump", "/usr/local/bin/evtx_dump"] {
            if FileManager.default.isExecutableFile(atPath: path) { return URL(fileURLWithPath: path) }
        }
        return nil
    }

    static func version() async -> String? {
        guard let url = executableURL else { return nil }
        let result = try? await ProcessRunner.run(executable: url.path, arguments: ["--version"])
        let text = (result?.output ?? "").trimmed
        return text.isEmpty ? nil : text
    }
}

enum WindowsLogImporter {
    static let maximumEvents = 100_000

    /// Reads any Event Viewer export: .evtx, XML, CSV, or JSON.
    static func load(url: URL) async throws -> WindowsImportResult {
        try await Task.detached(priority: .userInitiated) {
            let ext = url.pathExtension.lowercased()
            if ext == "etl" {
                throw WindowsImportError.unsupported(ext)
            }
            if ext == "evtx" || isEVTX(url) {
                return try loadEVTX(url: url)
            }
            if ext == "xml" {
                return try loadXML(url: url)
            }
            if ext == "csv" {
                return try loadCSV(url: url)
            }
            if ext == "json" {
                return try loadJSON(url: url)
            }
            // Unknown extension: try the content, most specific first.
            if let result = try? loadXML(url: url), !result.events.isEmpty { return result }
            if let result = try? loadJSON(url: url), !result.events.isEmpty { return result }
            if let result = try? loadCSV(url: url), !result.events.isEmpty { return result }
            throw WindowsImportError.unsupported(ext.isEmpty ? "log" : ext)
        }.value
    }

    static func isEVTX(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let magic = (try? handle.read(upToCount: 8)) ?? Data()
        return magic == Data("ElfFile\0".utf8)
    }

    // MARK: EVTX

    private static func loadEVTX(url: URL) throws -> WindowsImportResult {
        guard let tool = EVTXTool.executableURL else { throw WindowsImportError.parserMissing }
        let process = Process()
        process.executableURL = tool
        process.arguments = ["-o", "jsonl", url.path]
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
        } catch {
            throw WindowsImportError.parserFailed(error.localizedDescription)
        }

        var events: [LogEvent] = []
        var buffer = Data()
        var truncated = false
        let handle = stdout.fileHandleForReading
        while true {
            let chunk = (try? handle.read(upToCount: 262_144)) ?? Data()
            if chunk.isEmpty { break }
            buffer.append(chunk)
            while let newline = buffer.firstIndex(of: 0x0A) {
                let lineData = buffer[buffer.startIndex..<newline]
                buffer.removeSubrange(buffer.startIndex...newline)
                guard !lineData.isEmpty else { continue }
                let line = String(decoding: lineData, as: UTF8.self)
                if let event = eventFromEVTXJSONLine(line) { events.append(event) }
                if events.count >= maximumEvents { truncated = true; break }
            }
            if truncated { break }
        }
        if truncated { process.terminate() }
        let errorData = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let errorText = String(decoding: errorData, as: UTF8.self).trimmed
        if events.isEmpty {
            throw WindowsImportError.parserFailed(errorText.isEmpty ? "no events were readable" : errorText)
        }
        return WindowsImportResult(events: events.sorted { $0.date < $1.date }, format: "EVTX", truncated: truncated)
    }

    static func eventFromEVTXJSONLine(_ line: String) -> LogEvent? {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = object["Event"] as? [String: Any]
        else { return nil }
        return eventFromEventDictionary(event, raw: line)
    }

    private static func eventFromEventDictionary(_ event: [String: Any], raw: String) -> LogEvent? {
        guard let system = event["System"] as? [String: Any] else { return nil }
        let time = attributes(system["TimeCreated"])["SystemTime"] as? String ?? ""
        let date = LogDateParser.date(from: time) ?? .now
        let eventID = integer(system["EventID"])
        let levelNumber = integer(system["Level"])
        let level = level(forWindowsNumber: levelNumber)
        let provider = attributes(system["Provider"])["Name"] as? String ?? "Windows"
        let execution = attributes(system["Execution"])
        var eventData = fields(from: event["EventData"])
        if eventData.isEmpty { eventData = fields(from: event["UserData"]) }
        let message = messageText(event: event, eventData: eventData, eventID: eventID, provider: provider)

        var result = LogEvent(date: date, level: level, process: provider, message: message)
        result.origin = .windows
        result.provider = provider
        result.eventID = eventID
        result.channel = text(system["Channel"])
        result.computer = text(system["Computer"])
        result.task = integer(system["Task"])
        result.opcode = integer(system["Opcode"])
        result.keywords = text(system["Keywords"])
        result.recordID = integer(system["EventRecordID"])
        result.processID = integer(execution["ProcessID"]) ?? 0
        result.threadID = integer(execution["ThreadID"]) ?? 0
        result.user = text(attributes(system["Security"])["UserID"])
        result.eventData = eventData
        result.raw = raw
        return result
    }

    private static func messageText(event: [String: Any], eventData: [EventField],
                                    eventID: Int?, provider: String) -> String {
        if let rendering = event["RenderingInfo"] as? [String: Any] {
            let message = text(rendering["Message"]).trimmed
            if !message.isEmpty { return message }
        }
        let title = WindowsEventTitles.title(provider: provider, eventID: eventID)
        if !eventData.isEmpty {
            let data = eventData.map { "\($0.name): \($0.value)" }.joined(separator: "\n")
            return title.map { "\($0)\n\(data)" } ?? data
        }
        return title ?? "Event \(eventID ?? 0)"
    }

    // MARK: XML

    private static func loadXML(url: URL) throws -> WindowsImportResult {
        guard let data = try? Data(contentsOf: url) else {
            throw WindowsImportError.unreadable(url.lastPathComponent)
        }
        var events = try parseXMLData(data)
        let truncated = events.count > maximumEvents
        if truncated { events = Array(events.prefix(maximumEvents)) }
        return WindowsImportResult(events: events.sorted { $0.date < $1.date }, format: "XML", truncated: truncated)
    }

    /// Exposed for the in-app self-test.
    static func parseXMLData(_ data: Data) throws -> [LogEvent] {
        let delegate = WindowsXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() || !delegate.events.isEmpty else {
            throw WindowsImportError.parserFailed("the XML is not an Event Viewer export")
        }
        guard !delegate.events.isEmpty else { throw WindowsImportError.empty }
        return delegate.events
    }

    // MARK: CSV

    private static func loadCSV(url: URL) throws -> WindowsImportResult {
        guard let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16)
        else { throw WindowsImportError.unreadable(url.lastPathComponent) }
        let events = try parseCSVText(text)
        let truncated = events.count > maximumEvents
        return WindowsImportResult(events: Array(events.prefix(maximumEvents)),
                                   format: "CSV", truncated: truncated)
    }

    /// Exposed for the in-app self-test.
    static func parseCSVText(_ text: String) throws -> [LogEvent] {
        let firstLine = text.split(separator: "\n", maxSplits: 1).first ?? ""
        let delimiter: Character = firstLine.filter { $0 == ";" }.count > firstLine.filter { $0 == "," }.count ? ";" : ","
        let rows = csvRows(text, delimiter: delimiter)
        guard let header = rows.first else { throw WindowsImportError.empty }
        var keys = header.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
        if let first = keys.first, first.hasPrefix("\u{FEFF}") {
            keys[0].removeFirst()
        }
        func column(_ names: [String]) -> Int? {
            for name in names {
                if let index = keys.firstIndex(where: { $0 == name || $0.hasPrefix(name + " ") }) { return index }
            }
            return nil
        }
        let levelColumn = column(["level", "nível", "nivel", "ebene", "niveau"])
        let dateColumn = column(["date and time", "timecreated", "logged", "@timestamp", "date",
                                 "data e hora", "fecha y hora", "datum und uhrzeit", "date et heure"])
        let sourceColumn = column(["source", "provider", "provider name", "source name",
                                   "origem", "origen", "quelle"])
        let eventIDColumn = column(["event id", "eventid", "id", "id do evento", "id. de evento",
                                    "ereignis-id", "id d'événement"])
        guard dateColumn != nil || eventIDColumn != nil else {
            throw WindowsImportError.parserFailed("the CSV has no Event Viewer columns")
        }
        let messageColumn = column(["description", "message", "descrição", "descripción", "beschreibung"])
        let computerColumn = column(["computer", "computer name", "host", "computador", "equipo"])
        let userColumn = column(["user", "user id", "account name", "utilizador", "usuário",
                                 "usuario", "benutzer", "utilisateur"])
        let taskColumn = column(["task category", "task", "categoria da tarefa",
                                 "categoría de la tarea", "aufgabenkategorie", "catégorie de tâche"])
        let channelColumn = column(["channel", "log name", "canal", "kanal"])
        let keywordsColumn = column(["keywords", "palavras-chave", "palabras clave",
                                     "schlüsselwörter", "mots-clés"])

        var events: [LogEvent] = []
        var truncated = false
        for row in rows.dropFirst() where !row.allSatisfy({ $0.trimmed.isEmpty }) {
            func value(_ index: Int?) -> String {
                guard let index, index < row.count else { return "" }
                return row[index].trimmed
            }
            let date = LogDateParser.date(from: value(dateColumn)) ?? .now
            let level = level(forWindowsText: value(levelColumn))
            let source = value(sourceColumn)
            var event = LogEvent(date: date, level: level, process: source.isEmpty ? "Windows" : source,
                                 message: value(messageColumn))
            event.origin = .windows
            event.provider = source
            event.eventID = Int(value(eventIDColumn).prefix(while: { $0.isNumber }))
            event.computer = value(computerColumn)
            event.channel = value(channelColumn)
            event.keywords = value(keywordsColumn)
            event.user = value(userColumn)
            event.category = value(taskColumn)
            if event.message.isEmpty {
                event.message = "Event \(event.eventID.map(String.init) ?? "?") from \(event.provider.isEmpty ? "Windows" : event.provider)"
            }
            var raw: [String] = []
            for (index, _) in keys.enumerated() where index < row.count {
                raw.append("\(header[index]): \(row[index])")
            }
            event.raw = raw.joined(separator: "\n")
            events.append(event)
            if events.count >= maximumEvents { truncated = true; break }
        }
        guard !events.isEmpty else { throw WindowsImportError.empty }
        if truncated { return Array(events.prefix(maximumEvents)) }
        return events
    }

    /// RFC 4180-style rows, including quoted commas and line breaks.
    static func csvRows(_ text: String, delimiter: Character = ",") -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if quoted {
                if character == "\"" {
                    let next = text.index(after: index)
                    if next < text.endIndex, text[next] == "\"" {
                        field.append("\"")
                        index = next
                    } else {
                        quoted = false
                    }
                } else {
                    field.append(character)
                }
            } else {
                switch character {
                case "\"":
                    quoted = true
                case delimiter:
                    row.append(field)
                    field = ""
                case "\r":
                    break
                case "\n":
                    row.append(field)
                    field = ""
                    rows.append(row)
                    row = []
                default:
                    field.append(character)
                }
            }
            index = text.index(after: index)
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }

    // MARK: JSON

    private static func loadJSON(url: URL) throws -> WindowsImportResult {
        guard let data = try? Data(contentsOf: url) else {
            throw WindowsImportError.unreadable(url.lastPathComponent)
        }
        var events = try parseJSONData(data)
        let truncated = events.count > maximumEvents
        if truncated { events = Array(events.prefix(maximumEvents)) }
        return WindowsImportResult(events: events.sorted { $0.date < $1.date }, format: "JSON", truncated: truncated)
    }

    /// Exposed for the in-app self-test.
    static func parseJSONData(_ data: Data) throws -> [LogEvent] {
        var objects: [[String: Any]] = []
        if let root = try? JSONSerialization.jsonObject(with: data) {
            if let array = root as? [[String: Any]] {
                objects = array
            } else if let dictionary = root as? [String: Any] {
                if let events = dictionary["Events"] as? [[String: Any]] {
                    objects = events
                } else if let events = dictionary["events"] as? [[String: Any]] {
                    objects = events
                } else {
                    objects = [dictionary]
                }
            }
        } else if let text = String(data: data, encoding: .utf8) {
            // JSON lines
            objects = text.split(separator: "\n").compactMap { line in
                guard let lineData = line.data(using: .utf8) else { return nil }
                return try? JSONSerialization.jsonObject(with: lineData) as? [String: Any]
            }
        }
        let events = objects.compactMap { eventFromJSONObject($0) }
        guard !events.isEmpty else { throw WindowsImportError.empty }
        return events
    }

    static func eventFromJSONObject(_ object: [String: Any]) -> LogEvent? {
        if let event = object["Event"] as? [String: Any] {
            return eventFromEventDictionary(event, raw: jsonText(object))
        }
        if let winlog = object["winlog"] as? [String: Any] {
            return eventFromWinlogbeat(object, winlog: winlog)
        }
        if let system = object["System"] as? [String: Any] {
            return eventFromEventDictionary(["System": system, "EventData": object["EventData"] ?? [:]],
                                            raw: jsonText(object))
        }
        // Generic exports: EventID / Provider / TimeCreated / Message.
        let dateText = text(object["@timestamp"]).ifEmpty(text(object["TimeCreated"]))
            .ifEmpty(text(object["time"]))
        guard let date = LogDateParser.date(from: dateText) else { return nil }
        let provider = text(object["Provider"]).ifEmpty(text(object["Source"]))
            .ifEmpty(text(object["provider"]))
        let message = text(object["Message"]).ifEmpty(text(object["message"]))
            .ifEmpty(text(object["description"]))
        let level = level(forWindowsText: text(object["Level"]).ifEmpty(text(object["level"])))
        var event = LogEvent(date: date, level: level, process: provider.isEmpty ? "Windows" : provider,
                             message: message)
        event.origin = .windows
        event.provider = provider
        event.eventID = integer(object["EventID"]) ?? integer(object["event_id"]) ?? integer(object["event.code"])
        event.computer = text(object["Computer"]).ifEmpty(text(object["host"]))
        event.channel = text(object["Channel"]).ifEmpty(text(object["channel"]))
        event.raw = jsonText(object)
        return event
    }

    private static func eventFromWinlogbeat(_ object: [String: Any], winlog: [String: Any]) -> LogEvent? {
        let dateText = text(object["@timestamp"])
        guard let date = LogDateParser.date(from: dateText) else { return nil }
        let provider = text(winlog["provider_name"]).ifEmpty(text(winlog["provider"]))
        let levelText = text(winlog["level"]).ifEmpty((object["log"] as? [String: Any]).map { text($0["level"]) } ?? "")
        let eventID = integer(winlog["event_id"]) ?? integer(winlog["event_code"])
        var eventData: [EventField] = []
        if let data = winlog["event_data"] as? [String: Any] {
            eventData = data.keys.sorted().map { EventField(name: $0, value: text(data[$0])) }
        }
        let message = text(object["message"]).ifEmpty(text(winlog["message"]))
            .ifEmpty(eventData.map { "\($0.name): \($0.value)" }.joined(separator: "\n"))
        var event = LogEvent(date: date, level: level(forWindowsText: levelText),
                             process: provider.isEmpty ? "Windows" : provider, message: message)
        event.origin = .windows
        event.provider = provider
        event.eventID = eventID
        event.channel = text(winlog["channel"])
        event.computer = text(winlog["computer_name"]).ifEmpty(text(object["host"]))
        event.user = text(winlog["user"]).ifEmpty(text(winlog["user_data"]))
        event.eventData = eventData
        event.raw = jsonText(object)
        return event
    }

    // MARK: Shared helpers

    static func level(forWindowsNumber number: Int?) -> LogLevel {
        switch number {
        case 1: .fault
        case 2: .error
        case 3: .warning
        case 5: .debug
        default: .info
        }
    }

    static func level(forWindowsText text: String) -> LogLevel {
        switch text.lowercased().trimmingCharacters(in: .whitespaces) {
        case "critical", "fatal", "fault", "crítico", "critico", "kritisch", "critique": .fault
        case "error", "erro", "erreur", "fehler": .error
        case "warning", "warn", "aviso", "warnung", "avertissement", "audit failure": .warning
        case "verbose", "debug", "trace", "detalhado", "détaillé", "ausführlich": .debug
        default: .info
        }
    }

    private static func attributes(_ any: Any?) -> [String: Any] {
        (LogParser.value(any) as? [String: Any])?["#attributes"] as? [String: Any] ?? [:]
    }

    private static func fields(from any: Any?) -> [EventField] {
        guard let dictionary = LogParser.value(any) as? [String: Any] else { return [] }
        return dictionary.keys.filter { $0 != "#attributes" }.sorted().map { key in
            EventField(name: key, value: text(dictionary[key]))
        }
    }

    private static func text(_ any: Any?) -> String {
        switch LogParser.value(any) {
        case let string as String:
            return string
        case let number as NSNumber:
            return number.stringValue
        case let dictionary as [String: Any]:
            if let value = dictionary["#text"] { return text(value) }
            if dictionary.isEmpty { return "" }
            if let data = try? JSONSerialization.data(withJSONObject: dictionary),
               let string = String(data: data, encoding: .utf8) { return string }
            return ""
        case let array as [Any]:
            return array.map { text($0) }.joined(separator: ", ")
        default:
            return ""
        }
    }

    private static func integer(_ any: Any?) -> Int? {
        switch LogParser.value(any) {
        case let number as NSNumber: return number.intValue
        case let string as String: return Int(string.trimmed)
        case let dictionary as [String: Any]: return integer(dictionary["#text"])
        default: return nil
        }
    }

    private static func jsonText(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }
}

/// XMLParser delegate for Event Viewer XML exports (`<Events><Event>…`).
private final class WindowsXMLDelegate: NSObject, XMLParserDelegate {
    private struct Builder {
        var eventID: Int?
        var levelNumber: Int?
        var task: Int?
        var opcode: Int?
        var keywords = ""
        var date: Date?
        var recordID: Int?
        var channel = ""
        var computer = ""
        var provider = ""
        var user = ""
        var eventData: [EventField] = []
        var message = ""
    }

    private(set) var events: [LogEvent] = []
    private var builder: Builder?
    private var text = ""
    private var inEventData = false
    private var inRendering = false
    private var dataName = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        let name = localName(elementName)
        text = ""
        switch name {
        case "Event":
            builder = Builder()
        case "Provider":
            builder?.provider = attributeDict["Name"] ?? ""
        case "TimeCreated":
            builder?.date = LogDateParser.date(from: attributeDict["SystemTime"] ?? "")
        case "EventData":
            inEventData = true
        case "RenderingInfo":
            inRendering = true
        case "Data":
            dataName = attributeDict["Name"] ?? ""
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        let name = localName(elementName)
        let value = text.trimmed
        switch name {
        case "EventID": builder?.eventID = Int(value)
        case "Level": builder?.levelNumber = Int(value)
        case "Task": builder?.task = Int(value)
        case "Opcode": builder?.opcode = Int(value)
        case "Keywords": builder?.keywords = value
        case "EventRecordID": builder?.recordID = Int(value)
        case "Channel": builder?.channel = value
        case "Computer": builder?.computer = value
        case "Data":
            if inEventData {
                builder?.eventData.append(EventField(name: dataName.isEmpty ? "Data" : dataName, value: value))
            }
        case "Message":
            if inRendering, !value.isEmpty { builder?.message = value }
        case "Event":
            if let builder {
                events.append(makeEvent(builder))
            }
            builder = nil
        case "EventData":
            inEventData = false
        case "RenderingInfo":
            inRendering = false
        default:
            break
        }
        text = ""
    }

    private func makeEvent(_ builder: Builder) -> LogEvent {
        let level = WindowsLogImporter.level(forWindowsNumber: builder.levelNumber)
        let title = WindowsEventTitles.title(provider: builder.provider, eventID: builder.eventID)
        let dataText = builder.eventData.map { "\($0.name): \($0.value)" }.joined(separator: "\n")
        let fallback: String
        if let title {
            fallback = dataText.isEmpty ? title : "\(title)\n\(dataText)"
        } else {
            fallback = dataText
        }
        let message = builder.message.isEmpty ? fallback : builder.message
        var event = LogEvent(date: builder.date ?? .now, level: level,
                             process: builder.provider.isEmpty ? "Windows" : builder.provider,
                             message: message.isEmpty ? "Event \(builder.eventID ?? 0)" : message)
        event.origin = .windows
        event.provider = builder.provider
        event.eventID = builder.eventID
        event.task = builder.task
        event.opcode = builder.opcode
        event.keywords = builder.keywords
        event.recordID = builder.recordID
        event.channel = builder.channel
        event.computer = builder.computer
        event.user = builder.user
        event.eventData = builder.eventData
        var raw = [
            "EventID: \(builder.eventID.map(String.init) ?? "")",
            "Provider: \(builder.provider)",
            "Channel: \(builder.channel)",
            "Computer: \(builder.computer)",
            "Level: \(builder.levelNumber.map(String.init) ?? "")",
            "EventRecordID: \(builder.recordID.map(String.init) ?? "")",
        ]
        raw += builder.eventData.map { "\($0.name): \($0.value)" }
        event.raw = raw.joined(separator: "\n")
        return event
    }

    private func localName(_ name: String) -> String {
        name.split(separator: ":").last.map(String.init) ?? name
    }
}


/// Event Viewer resolves an event ID through provider message files. A raw
/// .evtx often has no rendering information, so show a useful title for the
/// common security and system events instead of a bare number.
enum WindowsEventTitles {
    static func title(provider: String, eventID: Int?) -> String? {
        guard let eventID else { return nil }
        let provider = provider.lowercased()
        let security = provider.contains("security-auditing")
        let system = provider.contains("service control manager")
            || provider.contains("kernel-power")
            || provider.contains("wer-systemerrorreporting")
            || provider.contains("user32")
            || provider.contains("group policy")
        let application = provider.contains("application error")
            || provider.contains("windows error reporting")
            || provider.contains(".net runtime")

        if security {
            switch eventID {
            case 4624: return "Successful sign-in"
            case 4625: return "Failed sign-in"
            case 4634, 4647: return "Sign-out"
            case 4672: return "Special privileges assigned to a sign-in"
            case 4688: return "A new process was created"
            case 4720: return "A user account was created"
            case 4726: return "A user account was deleted"
            case 4740: return "A user account was locked out"
            case 4776: return "A credential was validated"
            case 4611: return "A trusted logon process was registered"
            case 4673: return "A privileged service was called"
            case 5152: return "A packet was blocked by the firewall"
            case 5156: return "A connection was allowed by the firewall"
            case 5157: return "A connection was blocked by the firewall"
            case 1102: return "The audit log was cleared"
            default: return nil
            }
        }
        if system {
            switch eventID {
            case 41: return "The system shut down unexpectedly"
            case 1001: return "A bug check was recorded"
            case 1074: return "A restart or shutdown was requested"
            case 6008: return "The previous shutdown was unexpected"
            case 7000: return "A service failed to start"
            case 7031, 7034: return "A service terminated unexpectedly"
            case 7045: return "A service was installed"
            case 490: return "Group Policy could not be processed"
            default: return nil
            }
        }
        if application {
            switch eventID {
            case 1000: return "An application crashed"
            case 1001: return "Windows Error Reporting recorded a problem"
            case 1026: return "A .NET application reported an error"
            default: return nil
            }
        }
        return nil
    }
}
