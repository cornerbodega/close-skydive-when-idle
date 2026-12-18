import AppKit
import Security

// Require OpenAI's Developer ID application certificate and the Skydive identifier.
// A name, bundle ID or path on its own can also describe a different program.
enum Identity {
    private static func requirement() -> SecRequirement? {
        let rule = """
        identifier "com.openai.sky.dive" and anchor apple generic and
        certificate 1[field.1.2.840.113635.100.6.2.6] exists and
        certificate leaf[field.1.2.840.113635.100.6.1.13] exists and
        certificate leaf[subject.OU] = "2DC432GLL2"
        """
        var result: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, [], &result) == errSecSuccess else {
            return nil
        }
        return result
    }

    static func signedProcess(_ pid: pid_t) -> Bool {
        guard pid > 0, let rule = requirement() else { return false }
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        var code: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess,
              let code else { return false }
        return SecCodeCheckValidity(code, [], rule) == errSecSuccess
    }

    static func signedBundle(_ url: URL) -> Bool {
        guard let rule = requirement() else { return false }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess,
              let code else { return false }
        return SecStaticCodeCheckValidity(code, [], rule) == errSecSuccess
    }

    static func matches(_ app: NSRunningApplication, _ id: Instance) -> Bool {
        guard app.processIdentifier == id.pid, app.launchDate == id.launched,
              app.bundleIdentifier == target, app.isFinishedLaunching, !app.isTerminated,
              app.bundleURL?.standardizedFileURL.path == expectedBundle,
              app.executableURL?.path == expectedBundle + "/Contents/MacOS/Skydive" else {
            return false
        }
        return signedProcess(id.pid) && !app.isTerminated
    }
}
