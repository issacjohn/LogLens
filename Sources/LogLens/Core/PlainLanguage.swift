import Foundation

/// A short, human explanation of what a log entry usually means and what to
/// try next. Rules are deliberately conservative: a wrong guess is worse than
/// no guess.
struct Explanation: Hashable, Sendable {
    var title: String
    var body: String
    var symbol: String
}

enum PlainLanguage {
    static func explain(_ event: LogEvent) -> Explanation? {
        let message = event.message.lowercased()
        let haystack = [message, event.process.lowercased(), event.subsystem.lowercased(),
                        event.provider.lowercased(), event.channel.lowercased()].joined(separator: "\n")

        if event.origin == .windows, let explanation = ztnaExplanation(event) {
            return explanation
        }

        if event.origin == .windows, let explanation = windowsEventExplanation(event) {
            return explanation
        }

        if event.headline == "Details hidden by macOS" {
            return Explanation(
                title: "macOS hid the details",
                body: "Some system messages redact their values before any app can read them. The error itself is real, but the text is not available to LogLens or Console.",
                symbol: "eye.slash")
        }

        if contains(haystack, ["no space left", "disk is full", "enospc", "not enough space"]) {
            return Explanation(
                title: "The disk is full",
                body: "macOS could not write because the startup disk has no room left. Empty the Trash, remove large downloads, and check System Settings > General > Storage.",
                symbol: "internaldrive")
        }
        if contains(haystack, ["i/o error", "media error", "read error", "write error", "nvme", "ahci", "disk0", "apfs"]) {
            return Explanation(
                title: "A storage device reported a problem",
                body: "This is often a failing drive, a loose external disk, or a damaged file system. Back up important files, then run First Aid in Disk Utility.",
                symbol: "externaldrive.badge.exclamationmark")
        }
        if contains(haystack, ["panic", "watchdog", "bugcheck"]) {
            return Explanation(
                title: "The system had to recover",
                body: "A panic or watchdog means macOS stopped a component that did not respond in time. Check for macOS updates, disconnect new accessories, and look for a pattern in the time of day.",
                symbol: "bolt.heart")
        }
        if contains(haystack, ["out of memory", "jetsam", "memory pressure", "memorystatus"]) {
            return Explanation(
                title: "The Mac ran low on memory",
                body: "macOS ended or slowed a process to protect the system. Quit apps you are not using and check Activity Monitor for one app using a lot of memory.",
                symbol: "memorychip")
        }
        if contains(haystack, ["thermal", "throttl", "temperature", "hot"]) {
            return Explanation(
                title: "The Mac is protecting itself from heat",
                body: "Performance drops when a Mac gets hot. Keep vents clear, avoid soft surfaces, and close heavy apps if this keeps happening.",
                symbol: "thermometer.high")
        }
        if contains(haystack, ["code signature", "not signed", "library validation", "gatekeeper", "quarantine"]) {
            return Explanation(
                title: "macOS blocked an app or plug-in",
                body: "The item is not signed the way macOS expects. Reinstall it from its developer, or allow it in System Settings > Privacy & Security.",
                symbol: "checkmark.shield")
        }
        if contains(haystack, ["operation not permitted", "tcc", "sandbox", "access denied", "authorization denied"]) {
            return Explanation(
                title: "A privacy or file permission blocked the action",
                body: "Open System Settings > Privacy & Security and give the app access to the category it needs, such as Files, Screen Recording, or Full Disk Access.",
                symbol: "hand.raised")
        }
        if contains(haystack, ["wifi", "wi-fi", "airport", "en0", "802.11", "wlan", "network is unreachable"]) {
            return Explanation(
                title: "The network connection had trouble",
                body: "Wi‑Fi or DNS dropped a request. Turn Wi‑Fi off and on, move closer to the router, and try another network to see whether the problem is local.",
                symbol: "wifi.exclamationmark")
        }
        if contains(haystack, ["bluetooth", "corebluetooth", "btle"]) {
            return Explanation(
                title: "A Bluetooth device had trouble",
                body: "The Bluetooth connection was interrupted or a device did not answer. Turn Bluetooth off and on, then reconnect the device.",
                symbol: "wave.3.right.circle")
        }
        if contains(haystack, ["usb", "thunderbolt", "accessory"]) {
            return Explanation(
                title: "A connected accessory reported a problem",
                body: "Unplug the device and try another cable or port. If the message stops, the accessory or cable is the likely cause.",
                symbol: "cable.connector")
        }
        if contains(haystack, ["authentication", "password", "loginwindow", "credential", "account locked"]) {
            return Explanation(
                title: "A sign-in did not complete",
                body: "A password, token, or account check failed. Confirm the password, and if the account is locked, wait a few minutes or reset it.",
                symbol: "person.badge.key")
        }
        if contains(haystack, ["softwareupdate", "software update", "update failed"]) {
            return Explanation(
                title: "An update did not finish",
                body: "Free some disk space, stay on power, and try Software Update again in System Settings > General.",
                symbol: "arrow.triangle.2.circlepath")
        }

        switch event.level {
        case .fault:
            return Explanation(
                title: "A fault was recorded",
                body: "A fault is the most serious log level: a component reported that it could not continue. Look at the process and message above, and check whether it happens again.",
                symbol: "exclamationmark.octagon")
        case .error:
            return Explanation(
                title: "An operation failed",
                body: "An app or system service reported an error. It may be harmless once; if it repeats, update the app involved and restart the Mac.",
                symbol: "xmark.octagon")
        case .warning:
            return Explanation(
                title: "Something was not ideal",
                body: "A warning means the system recovered or continued with a fallback. It is worth watching if it repeats or comes with a visible problem.",
                symbol: "exclamationmark.triangle")
        case .info, .debug:
            return nil
        }
    }

    static func explain(crash: CrashReport) -> Explanation {
        Explanation(title: "What this means", body: crash.plainExplanation,
                    symbol: crash.kind.lowercased().contains("panic") ? "bolt.heart" : "exclamationmark.triangle")
    }

    /// Cisco Secure Client Zero Trust Access logs are common in network
    /// troubleshooting and put the whole story in one message string.
    private static func ztnaExplanation(_ event: LogEvent) -> Explanation? {
        let provider = event.provider.lowercased()
        let channel = event.channel.lowercased()
        guard provider.contains("csc_zta")
                || provider.contains("secure client")
                || channel.contains("zero trust") else { return nil }
        let message = event.message.lowercased()

        if message.contains("http_status:400") || message.contains("badrequest_400")
            || message.contains("statuscode=http_status:400") {
            return Explanation(
                title: "The ZTNA gateway rejected the connection",
                body: "The tunnel reached the gateway and the client certificate was accepted, but the gateway answered HTTP 400 before any application data. That is a server-side deny. Check the Secure Access Access Audit logs with the request-id or traceparent in this message.",
                symbol: "network.slash")
        }
        if message.contains("blocked") || message.contains("proxy-status")
            || message.contains("extractblockalerts") {
            return Explanation(
                title: "The gateway blocked this destination",
                body: "The gateway denied this TCP destination and the client did not receive a Proxy-Status header explaining why. The tunnel itself is healthy; the decision is server-side. Check the Access Audit log for this user, device, and destination around this time.",
                symbol: "network.slash")
        }
        if message.contains("enroll") {
            return Explanation(
                title: "This is an enrollment step",
                body: "The client is registering the device with the Zero Trust Access service. A successful enrollment is expected before any private resource can open.",
                symbol: "person.badge.key")
        }
        if message.contains("posture") {
            return Explanation(
                title: "This is a posture check",
                body: "The client is reporting device health to the service. A failed posture check can block access even when the tunnel itself is healthy.",
                symbol: "checkmark.shield")
        }
        if message.contains("tls") || message.contains("mtls") || message.contains("certificate") {
            return Explanation(
                title: "This is the tunnel security handshake",
                body: "The client and gateway are checking certificates. A completed handshake means the transport is healthy; a later HTTP 400 is a policy or routing decision, not a TLS failure.",
                symbol: "lock.shield")
        }
        if message.contains("connect") && (message.contains("fail") || message.contains("error")) {
            return Explanation(
                title: "A ZTNA connection attempt failed",
                body: "The tunnel could not complete this request. Compare the time with the Secure Access Access Audit log and the flow database to see whether the gateway rejected it or the client never sent it.",
                symbol: "network.slash")
        }
        return nil
    }

    private static func windowsEventExplanation(_ event: LogEvent) -> Explanation? {
        guard let id = event.eventID else { return nil }
        switch id {
        case 41:
            return Explanation(
                title: "Windows shut down unexpectedly",
                body: "Event 41 (Kernel-Power) means the PC lost power or restarted without shutting down cleanly. Check the power cable, battery, and recent hardware changes.",
                symbol: "powerplug")
        case 1001:
            return Explanation(
                title: "Windows recorded a bug check",
                body: "Event 1001 is a blue-screen report. Update drivers and Windows, and note the stop code in the message for a repair shop or IT support.",
                symbol: "bolt.heart")
        case 6008:
            return Explanation(
                title: "The previous shutdown was unexpected",
                body: "This usually follows a power loss or a hard reset. If it repeats, check the power supply and the event just before it.",
                symbol: "powerplug")
        case 1074:
            return Explanation(
                title: "A restart or shutdown was requested",
                body: "Event 1074 records who or what asked Windows to restart. This is normal during updates and installations.",
                symbol: "arrow.clockwise")
        case 4625:
            return Explanation(
                title: "A Windows sign-in failed",
                body: "Event 4625 is a failed logon. A few are normal; many in a row can mean a wrong saved password or someone guessing. Check the account and source computer.",
                symbol: "person.badge.key")
        case 4740:
            return Explanation(
                title: "A Windows account was locked",
                body: "Event 4740 means too many wrong passwords locked the account. Unlock it in Active Directory or Computer Management, then find the device still using the old password.",
                symbol: "lock")
        case 7045:
            return Explanation(
                title: "A new Windows service was installed",
                body: "Event 7045 lists a service that was added. Confirm it belongs to software you installed; unexpected services are worth investigating.",
                symbol: "gearshape.2")
        case 7031, 7034:
            return Explanation(
                title: "A Windows service stopped unexpectedly",
                body: "The service crashed or was ended by the system. Update the software that owns it; the service name in the message identifies it.",
                symbol: "gearshape.2")
        case 1102:
            return Explanation(
                title: "The Windows audit log was cleared",
                body: "Event 1102 means someone cleared the Security log. This can be routine maintenance or a sign of tampering. Check who was signed in at that time.",
                symbol: "trash")
        default:
            return nil
        }
    }

    private static func contains(_ haystack: String, _ needles: [String]) -> Bool {
        needles.contains { haystack.contains($0) }
    }
}
