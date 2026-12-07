import Foundation

/// XMLParser delegate for Event Viewer XML exports (`<Events><Event>…`).
final class WindowsXMLDelegate: NSObject, XMLParserDelegate {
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
        let dataText: String
        if builder.eventData.count == 1, let only = builder.eventData.first,
           only.name == "Data" || only.name == "Message", !only.value.isEmpty {
            dataText = only.value
        } else if !builder.eventData.isEmpty, builder.eventData.allSatisfy({ $0.name == "Data" }) {
            dataText = builder.eventData.map(\.value).filter { !$0.isEmpty }.joined(separator: "\n")
        } else {
            dataText = builder.eventData.map { "\($0.name): \($0.value)" }.joined(separator: "\n")
        }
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

