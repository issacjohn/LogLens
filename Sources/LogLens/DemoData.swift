import Foundation

/// Sample rows for snapshots and the seeded demo. This is only used with
/// APP_SEED=1; normal runs always show real logs.
enum DemoData {
    static func liveEvents(now: Date) -> [LogEvent] {
        var events: [LogEvent] = []
        let seeds: [(LogLevel, String, String, String, String)] = [
            (.error, "Safari", "com.apple.WebKit.Networking", "NetworkProcess",
             "Failed to load resource: A server with the specified hostname could not be found. (NSURLErrorDomain -1003)"),
            (.warning, "powerd", "com.apple.powerd", "assertions",
             "Process Safari.4242 Released PreventUserIdleDisplaySleep \"Playing video\" age:00:12:04"),
            (.info, "WindowServer", "com.apple.WindowServer", "Display",
             "Display 1: resolution 3456 x 2234, refresh rate 120.00 Hz"),
            (.fault, "bluetoothd", "com.apple.bluetooth", "CBDaemonServer",
             "Failed to connect to device 11111111-2222-3333-4444-555555555555 after 3 attempts"),
            (.info, "mDNSResponder", "com.apple.mDNSResponder", "Query",
             "Query for example.com. IN A returned 93.184.216.34"),
            (.debug, "cloudd", "com.apple.cloudkit", "state",
             "CKDRecordCache: requested record zone changes for com.apple.reminders"),
            (.error, "backupd", "com.apple.TimeMachine", "backup",
             "Backup failed: The operation could not be completed. No space left on device"),
            (.info, "kernel", "com.apple.kernel", "scheduler",
             "AppleARMPMU: PMU interrupt received, cycle count 849392"),
        ]
        for (index, seed) in seeds.enumerated() {
            var event = LogEvent(date: now.addingTimeInterval(Double(-index) * 17 - 2),
                                 level: seed.0, process: seed.1, message: seed.4)
            event.origin = .macOS
            event.subsystem = seed.2
            event.category = seed.4
            event.processID = 400 + index
            event.threadID = 9_000 + index
            event.senderImage = "/System/Library/Frameworks/\(seed.1).framework/\(seed.1)"
            event.isDetail = seed.0 == .debug
            events.append(event)
        }
        return events
    }

    static func historyEvents(now: Date) -> [LogEvent] {
        var events: [LogEvent] = []
        let messages: [(LogLevel, String, String, String, String)] = [
            (.error, "Safari", "com.apple.WebKit", "Networking",
             "Connection 42: received TLS alert: certificate has expired"),
            (.error, "nsurlsessiond", "com.apple.NSURLSession", "Task",
             "Task <A1B2C3> failed with error -1009 (The Internet connection appears to be offline.)"),
            (.warning, "kernel", "com.apple.kernel", "IO",
             "disk0s2: I/O error on read at block 998231, retrying"),
            (.info, "loginwindow", "com.apple.loginwindow", "session",
             "User logged in: issacjohn (uid 501)"),
            (.error, "com.apple.xpc.launchd", "com.apple.xpc.launchd", "service",
             "Service com.example.helper exited with abnormal code: 78"),
            (.info, "syspolicyd", "com.apple.syspolicy", "assessment",
             "Assessment passed for /Applications/Example.app"),
            (.warning, "apsd", "com.apple.apsd", "connection",
             "Connection to gateway.push.apple.com timed out; will retry"),
            (.fault, "ReportCrash", "com.apple.ReportCrash", "crash",
             "Saved crash report for Example.app version 3.2 (412)"),
            (.info, "softwareupdated", "com.apple.softwareupdate", "scan",
             "Finished scan: 1 update available (macOS 27.3)"),
            (.debug, "Spotlight", "com.apple.Spotlight", "index",
             "Indexed 128 items for volume Macintosh HD"),
        ]
        for (index, seed) in messages.enumerated() {
            var event = LogEvent(date: now.addingTimeInterval(Double(-index) * 420 - 30),
                                 level: seed.0, process: seed.1, message: seed.4)
            event.origin = .macOS
            event.subsystem = seed.2
            event.category = seed.3
            event.processID = 800 + index
            event.threadID = 12_000 + index
            event.isDetail = seed.0 == .debug
            events.append(event)
        }
        return events
    }

    static func windowsEvents(now: Date) -> [LogEvent] {
        var events: [LogEvent] = []
        let seeds: [(LogLevel, Int, String, String, String, [EventField])] = [
            (.fault, 41, "Microsoft-Windows-Kernel-Power", "System", "The system has rebooted without cleanly shutting down first.",
             [EventField(name: "BugcheckCode", value: "0"), EventField(name: "PowerButtonTimestamp", value: "0")]),
            (.error, 1001, "Microsoft-Windows-WER-SystemErrorReporting", "System", "The computer has rebooted from a bugcheck. The bugcheck was: 0x0000009f.",
             [EventField(name: "param1", value: "0x0000000000000009f")]),
            (.info, 4624, "Microsoft-Windows-Security-Auditing", "Security", "An account was successfully logged on.",
             [EventField(name: "TargetUserName", value: "issac"), EventField(name: "LogonType", value: "3")]),
            (.warning, 4625, "Microsoft-Windows-Security-Auditing", "Security", "An account failed to log on.",
             [EventField(name: "TargetUserName", value: "admin"), EventField(name: "Status", value: "0xc000006d")]),
            (.info, 7045, "Service Control Manager", "System", "A service was installed in the system: ExampleAgent",
             [EventField(name: "ServiceName", value: "ExampleAgent"), EventField(name: "ServiceType", value: "user mode service")]),
            (.warning, 7034, "Service Control Manager", "System", "The ExampleAgent service terminated unexpectedly. It has done this 3 time(s).",
             [EventField(name: "param1", value: "ExampleAgent")]),
            (.info, 1074, "User32", "System", "The process C:\\Windows\\system32\\svchost.exe has initiated the restart of computer WORKSTATION on behalf of user WORKSTATION\\issac.",
             [EventField(name: "reason", value: "Operating System: Service pack (Planned)")]),
            (.error, 490, "Microsoft-Windows-GroupPolicy", "System", "The Group Policy client failed to process policy. Access is denied.",
             [EventField(name: "ErrorCode", value: "5")]),
        ]
        for (index, seed) in seeds.enumerated() {
            var event = LogEvent(date: now.addingTimeInterval(Double(-index) * 900 - 60),
                                 level: seed.0, process: seed.2, message: seed.4)
            event.origin = .windows
            event.eventID = seed.1
            event.provider = seed.2
            event.channel = seed.3
            event.computer = "WORKSTATION"
            event.recordID = 18_000 + index
            event.user = seed.1 == 4624 || seed.1 == 4625 ? (seed.5.first?.value ?? "") : ""
            event.eventData = seed.5
            events.append(event)
        }
        return events
    }

    static func crashes(now: Date) -> [CrashReport] {
        [
            CrashReport(url: URL(fileURLWithPath: "/tmp/Example-2026-12-07.ips"),
                        date: now.addingTimeInterval(-3_600),
                        appName: "Example", bundleID: "com.example.app", version: "3.2 (412)",
                        osVersion: "macOS 27.2.1 (26B131)", kind: "App crash",
                        exceptionType: "EXC_BAD_ACCESS", termination: "Namespace SIGNAL, Code 11",
                        summary: "Namespace SIGNAL, Code 11", frames: [
                            "Example  -[Document save:] + 148",
                            "Example  -[Editor commitEditing] + 64",
                            "AppKit  -[NSApplication sendAction:to:from:] + 420",
                            "libsystem_kernel.dylib  __pthread_kill + 8",
                        ], raw: "Incident Identifier: 9D2F1C3A\nProcess: Example [4242]\nException Type: EXC_BAD_ACCESS (SIGSEGV)",
                        isSystem: false),
            CrashReport(url: URL(fileURLWithPath: "/tmp/ExcUserFault_Safari-2026-12-06.ips"),
                        date: now.addingTimeInterval(-86_400),
                        appName: "Safari", bundleID: "com.apple.Safari", version: "27.2 (19622)",
                        osVersion: "macOS 27.2.1 (26B131)", kind: "App unresponsive",
                        exceptionType: "EXC_GUARD", termination: "Namespace GUARD, Code 1",
                        summary: "The app stopped responding while waiting on a WebKit process",
                        frames: ["WebKit  WebPageProxy::waitForReply + 212",
                                 "Safari  -[BrowserWindowController windowDidResize:] + 88"],
                        raw: "Incident Identifier: 51A2B9E0\nProcess: Safari [31463]",
                        isSystem: true),
            CrashReport(url: URL(fileURLWithPath: "/tmp/ExampleHelper-2026-12-04.ips"),
                        date: now.addingTimeInterval(-3 * 86_400),
                        appName: "ExampleHelper", bundleID: "com.example.helper", version: "1.8",
                        osVersion: "macOS 27.2.1 (26B131)", kind: "Memory pressure",
                        exceptionType: "", termination: "Jetsam: per-process memory limit",
                        summary: "Jetsam: per-process memory limit",
                        frames: ["libsystem_malloc.dylib  malloc_zone_malloc + 96"],
                        raw: "Process: ExampleHelper [8821]",
                        isSystem: false),
        ]
    }

    static let sampleJSON = """
    [
      {
        "timestamp": "2026-12-14T09:41:12.482Z",
        "level": "Error",
        "process": "csc_zta_agent",
        "event_id": 1,
        "message": "http connect failed with statusCode=http_status:400 for stream=113",
        "data": {
          "destination": "198.51.100.20:25000",
          "proxy_http_code": 400,
          "stream": 113,
          "traceparent": "00-00000000000000000000000000000001-0000000000000001-01"
        }
      },
      {
        "timestamp": "2026-12-14T09:41:12.460Z",
        "level": "Information",
        "process": "csc_zta_agent",
        "event_id": 1,
        "message": "mtls handshake completed with client certificate",
        "data": {
          "gateway": "proxy.example.com:443",
          "cipher": "TLS_AES_256_GCM_SHA384"
        }
      },
      {
        "timestamp": "2026-12-14T09:41:12.401Z",
        "level": "Warning",
        "process": "csc_zta_agent",
        "event_id": 1,
        "message": "No Proxy-Status header for blocked TCP destination",
        "data": {
          "destination": "198.51.100.20:25000",
          "reason": "server-side deny"
        }
      }
    ]
    """
}
