import AppKit
import Foundation

/// Self-test for agents: runs the app's real parsers on fixed samples,
/// prints PASS or FAIL per check, and quits with exit code 0 or 1.
///   ~/Applications/LogLens.app/Contents/MacOS/LogLens --selftest
/// (tools/selftest.sh does this.)
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested() {
        guard requested else { return }
        // Print each line at once, so a crash keeps the lines before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        Task {
            try? await Task.sleep(for: .milliseconds(300))

            checkLogParsing()
            checkPredicate()
            checkWindowsJSON()
            checkWindowsXML()
            checkWindowsCSV()
            checkWinlogbeat()
            checkCrashReport()
            checkPlainLanguage()
            checkExports()
            checkSavedFilter()
            checkDateParsing()
            checkLocalizedCSV()
            checkScopesAndNames()
            checkIssueGrouping()
            checkDiagnosticSummary()
            checkWindowsFilters()
            checkUpdates()
            checkDataViewer()
            checkFileRouting()
            checkHAR()

            let realReports = await CrashReportLoader.load()
            if let first = realReports.first {
                check("reads this Mac's crash reports", !first.appName.isEmpty && first.date <= Date(),
                      "\(realReports.count) reports, first: \(first.appName)")
            } else {
                check("reads this Mac's crash reports", true, "none on this Mac")
            }

            if let result = try? await ProcessRunner.run(
                executable: "/usr/bin/log",
                arguments: ["show", "--style", "ndjson", "--no-pager", "--last", "2m"]) {
                let count = LogParser.events(fromJSONLines: result.output).count
                check("history command returns events", count > 0, "\(count) events")
            } else {
                check("history command returns events", false, "log show failed")
            }

            let version = await EVTXTool.version()
            check("bundled Windows parser runs", version?.contains("0.16.1") == true, version ?? "missing")

            if let fixture = Bundle.main.url(forResource: "sample-security", withExtension: "evtx") {
                let result = try? await WindowsLogImporter.load(url: fixture)
                check("parses a real .evtx file", (result?.events.count ?? 0) >= 7,
                      "\(result?.events.count ?? 0) events")
                check("real .evtx keeps Windows fields",
                      result?.events.contains { $0.eventID == 4625 && $0.provider.contains("Security") } == true)
            } else {
                check("parses a real .evtx file", false, "fixture missing")
            }

            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    private static func checkLogParsing() {
        let line = #"{"timestamp":"2026-12-07 10:02:04.232211+0530","messageType":"Error","eventMessage":"No space left on device","processImagePath":"/usr/sbin/backupd","subsystem":"com.apple.TimeMachine","category":"backup","processID":88,"threadID":99}"#
        let event = LogParser.event(fromJSONLine: line)
        check("ndjson parses an event", event != nil)
        check("ndjson keeps the process name", event?.process == "backupd", event?.process ?? "nil")
        check("ndjson maps Error level", event?.level == .error)
        check("ndjson keeps subsystem", event?.subsystem == "com.apple.TimeMachine")
        check("ndjson keeps message", event?.message == "No space left on device")

        let bad = "not json"
        check("ndjson skips malformed lines", LogParser.event(fromJSONLine: bad) == nil)
    }

    private static func checkPredicate() {
        var query = LogQuery()
        query.process = "Safari"
        query.scope = .problems
        let predicate = query.predicate(includingText: false) ?? ""
        check("predicate quotes the process", predicate.contains(#"process == "Safari""#), predicate)
        check("predicate includes problems", predicate.contains("messageType"), predicate)

        query.text = #"disk "full""#
        let withText = query.predicate(includingText: true) ?? ""
        check("predicate escapes quotes", withText.contains(#"\""#), withText)

        let stream = query.streamArguments()
        check("scope problems asks for the right stream", !stream.contains("--debug"))
        query.scope = .everything
        check("scope everything asks for debug", query.streamArguments().contains("--debug"))
    }

    private static func checkWindowsJSON() {
        let line = ##"{"Event":{"System":{"Provider":{"#attributes":{"Name":"Microsoft-Windows-Security-Auditing"}},"EventID":4624,"Level":0,"Task":12544,"TimeCreated":{"#attributes":{"SystemTime":"2016-07-08T18:12:51.6816408Z"}},"EventRecordID":2,"Channel":"Security","Computer":"PC"},"EventData":{"TargetUserName":"SYSTEM"},"RenderingInfo":{"Message":"An account was successfully logged on."}}}"##
        let event = WindowsLogImporter.eventFromEVTXJSONLine(line)
        check("evtx json parses", event != nil)
        check("evtx json keeps event id", event?.eventID == 4624, String(event?.eventID ?? -1))
        check("evtx json keeps provider", event?.provider == "Microsoft-Windows-Security-Auditing")
        check("evtx json maps Information level", event?.level == .info)
        check("evtx json keeps the rendering message",
              event?.message == "An account was successfully logged on.", event?.message ?? "nil")
        check("evtx json keeps event data", event?.eventData.first?.value == "SYSTEM")

        let noRendering = ##"{"Event":{"System":{"Provider":{"#attributes":{"Name":"Microsoft-Windows-Security-Auditing"}},"EventID":4625,"Level":2,"TimeCreated":{"#attributes":{"SystemTime":"2016-07-08T18:12:51.6816408Z"}},"Channel":"Security"},"EventData":{"TargetUserName":"admin"}}}"##
        let friendly = WindowsLogImporter.eventFromEVTXJSONLine(noRendering)
        check("raw security events get a friendly title",
              friendly?.message.hasPrefix("Failed sign-in") == true, friendly?.message ?? "nil")
    }

    private static func checkWindowsXML() {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <Events>
          <Event xmlns="http://schemas.microsoft.com/win/2004/08/events/event">
            <System>
              <Provider Name="Microsoft-Windows-Security-Auditing"/>
              <EventID>4625</EventID>
              <Level>2</Level>
              <Task>13824</Task>
              <TimeCreated SystemTime="2016-07-08T18:12:51.6816408Z"/>
              <EventRecordID>9</EventRecordID>
              <Channel>Security</Channel>
              <Computer>WORKSTATION</Computer>
            </System>
            <EventData><Data Name="TargetUserName">admin</Data></EventData>
            <RenderingInfo><Message>An account failed to log on.</Message></RenderingInfo>
          </Event>
        </Events>
        """
        let events = (try? WindowsLogImporter.parseXMLData(Data(xml.utf8))) ?? []
        check("xml export parses one event", events.count == 1, "\(events.count)")
        let event = events.first
        check("xml keeps event id", event?.eventID == 4625)
        check("xml maps Error level", event?.level == .error)
        check("xml keeps channel", event?.channel == "Security")
        check("xml keeps message", event?.message == "An account failed to log on.")
        check("xml keeps event data name", event?.eventData.first?.name == "TargetUserName")
    }

    private static func checkWindowsCSV() {
        let csv = ##"""
        Level,Date and Time,Source,Event ID,Task Category,Computer,Description
        Error,12/7/2026 10:02:04 AM,Example Source,4625,Logon,WORKSTATION,"Failed logon, user ""admin"""
        """##
        let events = (try? WindowsLogImporter.parseCSVText(csv)) ?? []
        check("csv export parses one event", events.count == 1, "\(events.count)")
        let event = events.first
        check("csv keeps event id", event?.eventID == 4625)
        check("csv maps Error level", event?.level == .error)
        check("csv keeps source", event?.provider == "Example Source")
        check("csv keeps quoted message", event?.message == "Failed logon, user \"admin\"", event?.message ?? "nil")
        check("csv keeps computer", event?.computer == "WORKSTATION")
    }

    private static func checkWinlogbeat() {
        let json = #"{"@timestamp":"2026-12-07T10:02:04.000Z","message":"Failed logon","winlog":{"provider_name":"Microsoft-Windows-Security-Auditing","event_id":4625,"channel":"Security","computer_name":"PC","event_data":{"TargetUserName":"admin"}}}"#
        let events = (try? WindowsLogImporter.parseJSONData(Data(json.utf8))) ?? []
        check("winlogbeat json parses", events.count == 1, "\(events.count)")
        check("winlogbeat keeps event id", events.first?.eventID == 4625)
        check("winlogbeat keeps message", events.first?.message == "Failed logon")
        check("winlogbeat keeps event data", events.first?.eventData.first?.value == "admin")
    }

    private static func checkCrashReport() {
        let header = #"{"app_name":"Example","timestamp":"2026-12-07 07:22:50.00 +0530","bug_type":"309","os_version":"macOS 27.2.1","bundleID":"com.example.app"}"#
        let body = #"{"exception":{"type":"EXC_BAD_ACCESS"},"termination":{"namespace":"SIGNAL","code":11,"indicator":"Segmentation fault"},"faultingThread":0,"threads":[{"frames":[{"imageIndex":0,"imageOffset":12,"symbol":"main"}]}],"usedImages":[{"name":"Example"}]}"#
        let url = FileManager.default.temporaryDirectory.appending(path: "LogLens-self-test.ips")
        try? (header + "\n" + body).write(to: url, atomically: true, encoding: .utf8)
        let report = CrashReportLoader.parse(url: url, isSystem: false)
        try? FileManager.default.removeItem(at: url)
        check("crash report parses", report != nil)
        check("crash keeps app name", report?.appName == "Example", report?.appName ?? "nil")
        check("crash keeps exception", report?.exceptionType == "EXC_BAD_ACCESS")
        check("crash keeps termination", report?.termination == "Segmentation fault", report?.termination ?? "nil")
        check("crash resolves a frame", report?.frames.first?.contains("Example") == true)
        check("crash has plain explanation", report?.plainExplanation.isEmpty == false)
        check("crash summary text names the app", report?.reportText.contains("Example") == true)
        check("crash summary text includes a frame", report?.reportText.contains("main") == true)
    }

    private static func checkPlainLanguage() {
        var disk = LogEvent(date: .now, level: .error, process: "backupd",
                            message: "Backup failed: No space left on device")
        disk.origin = .macOS
        check("disk error gets an explanation", PlainLanguage.explain(disk)?.title == "The disk is full",
              PlainLanguage.explain(disk)?.title ?? "nil")

        var login = LogEvent(date: .now, level: .warning, process: "Microsoft-Windows-Security-Auditing",
                             message: "An account failed to log on.")
        login.origin = .windows
        login.eventID = 4625
        check("failed Windows logon gets an explanation",
              PlainLanguage.explain(login)?.title == "A Windows sign-in failed")

        let quiet = LogEvent(date: .now, level: .info, process: "mDNSResponder", message: "Query returned 1 answer")
        check("normal info has no scary advice", PlainLanguage.explain(quiet) == nil)

        var zta = LogEvent(date: .now, level: .error, process: "csc_zta_agent",
                           message: "http connect failed with statusCode=http_status:400 for stream=113")
        zta.origin = .windows
        zta.provider = "csc_zta_agent"
        zta.channel = "Cisco Secure Client - Zero Trust Access"
        check("ZTNA 400 gets a specific explanation",
              PlainLanguage.explain(zta)?.title == "The ZTNA gateway rejected the connection",
              PlainLanguage.explain(zta)?.title ?? "nil")

        var blocked = zta
        blocked.message = "NotificationHandler: No Proxy-Status header for blocked TCP destination [198.51.100.20]:25000"
        check("ZTNA block gets a specific explanation",
              PlainLanguage.explain(blocked)?.title == "The gateway blocked this destination",
              PlainLanguage.explain(blocked)?.title ?? "nil")
    }

    private static func checkExports() {
        var event = LogEvent(date: .now, level: .error, process: "Example", message: "Text, with a \"quote\"")
        event.origin = .macOS
        let csv = EventExporter.csv([event])
        check("csv export quotes commas", csv.contains("\"Text, with a \"\"quote\"\"\""), csv)
        check("json export contains the message", EventExporter.json([event]).contains("quote"))
        check("text report contains the process", EventExporter.report(event).contains("Process:   Example"))
    }

    private static func checkSavedFilter() {
        let filter = SavedFilter(name: "Wi-Fi", text: "wifi", scope: .problems, range: .lastDay)
        guard let data = try? JSONEncoder().encode(filter),
              let decoded = try? JSONDecoder().decode(SavedFilter.self, from: data) else {
            check("saved filter round-trips", false, "encode failed")
            return
        }
        check("saved filter round-trips", decoded == filter)
    }

    private static func checkDateParsing() {
        check("parses a macOS timestamp",
              LogDateParser.date(from: "2026-12-07 10:02:04.232211+0530") != nil)
        check("parses a Windows SystemTime",
              LogDateParser.date(from: "2016-07-08T18:12:51.6816408Z") != nil)
        check("parses a crash report timestamp",
              LogDateParser.date(from: "2026-12-07 07:22:50.00 +0530") != nil)
        check("rejects nonsense dates", LogDateParser.date(from: "not a date") == nil)
    }

    private static func checkLocalizedCSV() {
        let csv = """
        Nível;Data e Hora;Origem;ID do Evento;Categoria da Tarefa;Computador;Descrição
        Erro;07/12/2026 10:02:04;Exemplo;4625;Logon;PC;Falha ao iniciar sessão
        """
        let events = (try? WindowsLogImporter.parseCSVText(csv)) ?? []
        check("localized csv with semicolons parses", events.count == 1, "\(events.count)")
        check("localized csv keeps level", events.first?.level == .error)
        check("localized csv keeps source", events.first?.provider == "Exemplo")
        check("localized csv keeps event id", events.first?.eventID == 4625)
    }

    private static func checkScopesAndNames() {
        var info = LogEvent(date: .now, level: .info, process: "kernel", message: "Routine message")
        info.isDetail = true
        check("standard scope hides info-level detail", !LogScope.standard.allows(info))
        check("detailed scope shows info-level detail", LogScope.detailed.allows(info))

        let url = URL(fileURLWithPath: "/tmp/spotlightknowledged_2026-12-07-104942_HOST.cpu_resource.diag")
        check("report names drop the date stamp",
              CrashReportLoader.friendlyName(for: url) == "spotlightknowledged",
              CrashReportLoader.friendlyName(for: url))

        let hidden = LogEvent(date: .now, level: .error, process: "duetexpertd", message: "<private>")
        check("hidden values get a readable row", hidden.headline == "Details hidden by macOS")
    }

    private static func checkIssueGrouping() {
        let now = Date()
        var first = LogEvent(date: now, level: .error, process: "Safari",
                             message: "Failed to load resource 12345")
        first.origin = .macOS
        var second = LogEvent(date: now.addingTimeInterval(-30), level: .error, process: "Safari",
                              message: "Failed to load resource 67890")
        second.origin = .macOS
        var other = LogEvent(date: now, level: .error, process: "Mail",
                             message: "Connection timed out at /Users/example/file")
        other.origin = .macOS

        let groups = IssueGrouper.groups(from: [first, second, other], limit: 5)
        check("issue grouping merges variable numbers", groups.first?.count == 2, "\(groups.first?.count ?? 0)")
        check("issue grouping keeps apps apart", groups.count == 2, "\(groups.count)")
        check("issue signature removes paths",
              IssueGrouper.signature(for: other.message).contains("<path>"),
              IssueGrouper.signature(for: other.message))
    }

    private static func checkFileRouting() {
        check("router sends .log to the text viewer",
              FileRouter.destination(for: URL(fileURLWithPath: "sample.log")) == .data)
        check("router sends .txt to the text viewer",
              FileRouter.destination(for: URL(fileURLWithPath: "notes.txt")) == .data)
        check("router sends .json to the data viewer",
              FileRouter.destination(for: URL(fileURLWithPath: "config.json"),
                                     data: Data(#"{"event":"login","ok":true}"#.utf8)) == .data)
        check("router sends .xml to the data viewer",
              FileRouter.destination(for: URL(fileURLWithPath: "feed.xml"),
                                     data: Data("<log><event>ok</event></log>".utf8)) == .data)
        check("router sends .har to HAR",
              FileRouter.destination(for: URL(fileURLWithPath: "capture.har")) == .har)
        check("router sends .evtx to Windows Events",
              FileRouter.destination(for: URL(fileURLWithPath: "Security.evtx")) == .windows)
        check("router sends .logarchive to History",
              FileRouter.destination(for: URL(fileURLWithPath: "system.logarchive")) == .archive)
        check("router sends Event Viewer XML to Windows Events",
              FileRouter.destination(for: URL(fileURLWithPath: "events.xml"),
                                     data: Data("<Events><Event><System/></Event></Events>".utf8)) == .windows)
        check("router sends Event Viewer JSON to Windows Events",
              FileRouter.destination(for: URL(fileURLWithPath: "events.json"),
                                     data: Data(#"{"Event":{"System":{}}}"#.utf8)) == .windows)
        check("router sends HAR JSON without the extension to HAR",
              FileRouter.destination(for: URL(fileURLWithPath: "capture.json"),
                                     data: Data(DemoData.sampleHAR.utf8)) == .har)
    }

    private static func checkHAR() {
        let data = Data(DemoData.sampleHAR.utf8)
        let archive = try? HARParser.parse(data: data, url: URL(fileURLWithPath: "example.har"))
        check("HAR parses", archive != nil)
        check("HAR keeps requests", archive?.entries.count == 6, "\(archive?.entries.count ?? 0)")
        check("HAR keeps response status", archive?.entries.contains { $0.response.status == 401 } == true)
        check("HAR keeps methods", archive?.entries.contains { $0.request.method == "POST" } == true)
        check("HAR totals requests", archive?.summary.count == 6)
        check("HAR marks a server error", archive?.entries.contains { $0.statusClass == .serverError } == true)
        check("HAR marks binary content", archive?.entries.contains { $0.kind == .image && $0.response.content.text == nil } == true)
        check("HAR detector accepts .har",
              HARParser.looksLikeHAR(url: URL(fileURLWithPath: "example.har")))
        check("HAR detector rejects generic JSON",
              !HARParser.looksLikeHAR(url: URL(fileURLWithPath: "generic.json"),
                                      data: Data(#"{"name":"LogLens"}"#.utf8)))
    }

    private static func checkDataViewer() {
        let jsonURL = URL(fileURLWithPath: "sample.json")
        let json = Data(#"{"name":"LogLens","count":2}"#.utf8)
        let pretty = DataFormatter.prettyJSON(json, url: jsonURL)
        check("json pretty-prints", pretty?.text.contains("\n") == true, pretty?.text ?? "nil")
        check("json keeps the keys", pretty?.text.contains("\"name\"") == true)

        let jsonl = Data("{\"a\":1}\n{\"b\":2}\n".utf8)
        let lines = DataFormatter.prettyJSON(jsonl, url: URL(fileURLWithPath: "sample.jsonl"))
        check("jsonl pretty-prints each line", lines?.text.contains("\n\n") == true, lines?.text ?? "nil")

        let xml = Data("<root><item name=\"one\">value</item></root>".utf8)
        let prettyXML = DataFormatter.prettyXML(xml)
        check("xml pretty-prints", prettyXML?.contains("\n") == true, prettyXML ?? "nil")

        check("json format is detected",
              DataFormatter.format(for: jsonURL, data: json) == .json)
        check("xml format is detected",
              DataFormatter.format(for: URL(fileURLWithPath: "sample.xml"), data: xml) == .xml)

        let logURL = URL(fileURLWithPath: "agent.log")
        let log = Data("[2026-12-15 09:12:44] INFO started\r\n[2026-12-15 09:12:45] ERROR failed\r\n".utf8)
        check("log files stay text, not JSON or XML",
              DataFormatter.format(for: logURL, data: log) == .text)
        let logDocument = DataFormatter.document(data: log, url: logURL)
        check("log lines are kept", logDocument.pretty.contains("ERROR failed"), logDocument.pretty)
        check("log line endings are normalized in formatted view",
              !logDocument.pretty.contains("\r\n") && logDocument.raw.contains("\r\n"))
        let syslog = Data("<134>Dec 15 09:12:44 host agent[42]: started\n".utf8)
        check("syslog priority is not mistaken for XML",
              DataFormatter.format(for: URL(fileURLWithPath: "syslog.log"), data: syslog) == .text)

        var utf16 = Data([0xFF, 0xFE])
        utf16.append("2026-12-15 INFO ready\r\n".data(using: .utf16LittleEndian) ?? Data())
        let decoded = DataFormatter.document(data: utf16, url: URL(fileURLWithPath: "windows.log"))
        check("UTF-16 logs are decoded",
              decoded.pretty.contains("INFO ready") && !decoded.pretty.contains("\0"),
              decoded.pretty)

        check("text files are detected",
              DataFormatter.format(for: URL(fileURLWithPath: "notes.txt"),
                                   data: Data("{\"note\":\"hello\"}".utf8)) == .text)

        if let binary = try? PropertyListSerialization.data(
            fromPropertyList: ["name": "LogLens"], format: .binary, options: 0) {
            let plist = DataFormatter.document(data: binary, url: URL(fileURLWithPath: "sample.plist"))
            check("binary plists show as XML",
                  plist.format == .xml && plist.pretty.contains("<key>name</key>"),
                  plist.pretty)
        }

        let genericLog = Data(#"{"event":"startup","level":"info","message":"ready"}"#.utf8)
        check("generic JSON logs stay in the viewer",
              !WindowsLogDetector.isWindowsLog(url: URL(fileURLWithPath: "agent.json"), data: genericLog))
        let lowercaseXML = Data("<events><event><name>login</name></event></events>".utf8)
        check("generic XML logs stay in the viewer",
              !WindowsLogDetector.isWindowsLog(url: URL(fileURLWithPath: "agent.xml"), data: lowercaseXML))

        let eventXML = Data("<Events><Event><System><EventID>1</EventID></System></Event></Events>".utf8)
        check("event viewer xml is routed to Windows",
              WindowsLogDetector.isWindowsLog(url: URL(fileURLWithPath: "events.xml"), data: eventXML))
        check("generic xml stays in the viewer",
              !WindowsLogDetector.isWindowsLog(url: URL(fileURLWithPath: "generic.xml"), data: xml))
        let eventJSON = Data(#"{"Event":{"System":{}}}"#.utf8)
        check("event viewer json is routed to Windows",
              WindowsLogDetector.isWindowsLog(url: URL(fileURLWithPath: "events.json"), data: eventJSON))
    }

    private static func checkUpdates() {
        check("a newer version compares higher", UpdateController.isNewer("0.1.1", than: "0.1"))
        check("an older version is not newer", !UpdateController.isNewer("0.1", than: "0.1.1"))
        check("the same version is not newer", !UpdateController.isNewer("0.1.1", than: "0.1.1"))
        let sha = String(repeating: "a", count: 64) + "  LogLens-0.1.1.dmg\n"
        check("checksum parser reads the first token",
              (try? UpdateController.checksum(from: Data(sha.utf8))) == String(repeating: "a", count: 64))
    }

    private static func checkWindowsFilters() {
        let model = AppModel()
        var error = LogEvent(date: .now, level: .error, process: "csc_zta_agent", message: "blocked")
        error.origin = .windows
        error.provider = "csc_zta_agent"
        error.channel = "System"
        var info = LogEvent(date: .now, level: .info, process: "csc_zta_agent", message: "started")
        info.origin = .windows
        info.provider = "csc_zta_agent"
        info.channel = "Security"
        model.windowsEvents = [error, info]
        model.windowsLevels = [.error]
        check("windows level chips filter the list", model.filteredWindows.count == 1)
        model.windowsLevels = Set(LogLevel.allCases)
        model.windowsChannel = "Security"
        check("windows channel picker filters the list", model.filteredWindows.first?.channel == "Security")
    }

    private static func checkDiagnosticSummary() {
        let model = AppModel()
        model.overview.problemCount = 5
        model.overview.faultCount = 1
        model.overview.errorCount = 4
        model.overview.topIssues = []
        let summary = model.diagnosticSummary
        check("diagnostic summary counts problems", summary.contains("Problems: 5 (1 faults, 4 errors)"), summary)
        check("diagnostic summary handles no issues", summary.contains("Top issues: none."))
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Quits through NSApp.terminate, never exit(), and closes sheets first:
    /// an open sheet refuses terminate, and the run would wait forever.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
