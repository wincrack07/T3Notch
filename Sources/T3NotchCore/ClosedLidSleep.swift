import Foundation

/// Keeps the Mac awake with its lid closed by turning on pmset's `disablesleep`,
/// which is what Amphetamine does on Apple silicon. Only root may change it, so a
/// one-time admin prompt installs a sudoers rule that allows exactly the two pmset
/// commands below and nothing else. Any rule granting them works, such as one
/// installed by hand or by another tool.
public enum ClosedLidSleep {
    public static let ruleFile = "/private/etc/sudoers.d/t3notch"
    static let pmset = "/usr/bin/pmset"
    static let sudo = "/usr/bin/sudo"

    static func pmsetArguments(disabled: Bool) -> [String] {
        ["-a", "disablesleep", disabled ? "1" : "0"]
    }

    /// Names the user by uid, which needs no escaping in sudoers.
    public static func sudoersRule(userID: UInt32) -> String {
        "#\(userID) ALL=(root) NOPASSWD: \(pmset) -a disablesleep 1, \(pmset) -a disablesleep 0\n"
    }

    /// Run as root. visudo checks the rule before it lands, since a broken sudoers
    /// file would lock sudo out entirely.
    static func installScript(userID: UInt32) -> String {
        let rule = sudoersRule(userID: userID).trimmingCharacters(in: .newlines)
        return [
            "set -e",
            "f=$(/usr/bin/mktemp)",
            "trap '/bin/rm -f \"$f\"' EXIT",
            "/usr/bin/printf '%s\\n' '\(rule)' > \"$f\"",
            "/usr/sbin/visudo -cqf \"$f\"",
            "/usr/bin/install -m 0440 -o root -g wheel \"$f\" \(ruleFile)",
        ].joined(separator: "; ")
    }

    static func appleScriptString(_ text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    static func installAppleScript(userID: UInt32) -> String {
        "do shell script \(appleScriptString(installScript(userID: userID))) "
            + "with prompt \(appleScriptString("T3Notch wants to keep your Mac awake with the lid closed.")) "
            + "with administrator privileges"
    }

    public enum InstallOutcome: Equatable, Sendable {
        case installed
        case cancelled
        case failed(String)
    }

    /// Shows the system's admin prompt. NSAppleScript belongs on the main thread, and
    /// running it in-process makes the prompt name T3Notch rather than osascript.
    @MainActor
    public static func installRule(userID: UInt32 = getuid()) -> InstallOutcome {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: installAppleScript(userID: userID)) else {
            return .failed("Could not prepare the authorization prompt.")
        }
        script.executeAndReturnError(&error)
        guard let error else { return .installed }
        if error[NSAppleScript.errorNumber] as? Int == -128 { return .cancelled }
        return .failed(error[NSAppleScript.errorMessage] as? String ?? "Authorization failed.")
    }

    /// True when sudo runs both pmset commands without asking for a password.
    public static func isPermitted() async -> Bool {
        for disabled in [true, false] {
            let result = await run(sudo, ["-n", "-l", pmset] + pmsetArguments(disabled: disabled))
            guard result?.status == 0 else { return false }
        }
        return true
    }

    public enum Failure: Error, LocalizedError {
        case commandFailed(String)

        public var errorDescription: String? {
            switch self {
            case let .commandFailed(message): message
            }
        }
    }

    public static func setSleepDisabled(_ disabled: Bool) async throws {
        let result = await run(sudo, ["-n", pmset] + pmsetArguments(disabled: disabled))
        guard let result, result.status == 0 else {
            throw Failure.commandFailed(result?.output.nilIfEmpty ?? "pmset did not run")
        }
    }

    /// For quitting, when there is no later run loop turn to wait for.
    @discardableResult
    public static func setSleepDisabledNow(_ disabled: Bool) -> Bool {
        runNow(sudo, ["-n", pmset] + pmsetArguments(disabled: disabled))?.status == 0
    }

    /// The live `SleepDisabled` value, or nil when pmset could not be read.
    public static func readSleepDisabled() async -> Bool? {
        guard let result = await run(pmset, ["-g"]), result.status == 0 else { return nil }
        return parseSleepDisabled(result.output)
    }

    static func parseSleepDisabled(_ pmsetOutput: String) -> Bool? {
        for line in pmsetOutput.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            if fields.count == 2, fields[0] == "SleepDisabled" {
                return fields[1] == "1"
            }
        }
        return nil
    }

    /// A shell that outlives the app: once `appPID` is gone, by quitting or by a
    /// crash, it turns sleep back on, so a Mac in a bag is never left unable to
    /// sleep. The app stops it with SIGTERM when it turns sleep back on itself.
    public static func startWatchdog(appPID: Int32 = ProcessInfo.processInfo.processIdentifier) -> Process? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = watchdogArguments(appPID: appPID)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            return process
        } catch {
            return nil
        }
    }

    static func watchdogArguments(appPID: Int32) -> [String] {
        let reset = ([sudo, "-n", pmset] + pmsetArguments(disabled: false)).joined(separator: " ")
        return [
            "-c",
            "trap '' INT HUP; while /bin/kill -0 \"$0\" 2>/dev/null; do /bin/sleep 2; done; exec \(reset)",
            String(appPID),
        ]
    }

    struct CommandResult {
        let status: Int32
        let output: String
    }

    private static func run(_ path: String, _ arguments: [String]) async -> CommandResult? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: runNow(path, arguments))
            }
        }
    }

    /// Output is the trimmed stdout, or stderr when stdout is empty.
    private static func runNow(_ path: String, _ arguments: [String]) -> CommandResult? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        do {
            try process.run()
        } catch {
            return nil
        }
        let out = stdout.fileHandleForReading.readDataToEndOfFile()
        let err = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let errorText = String(decoding: err, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return CommandResult(status: process.terminationStatus, output: text.isEmpty ? errorText : text)
    }
}
