import Foundation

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
