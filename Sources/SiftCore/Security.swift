import Foundation

public enum Severity: String, Codable, Sendable, CaseIterable, Comparable {
    /// Behaves like malware: hidden code, downloads and runs things.
    case danger
    /// Unusual and worth checking.
    case warning
    /// Not harmful, but worth knowing or tidying.
    case info

    public var label: String {
        switch self {
        case .danger: "Threat"
        case .warning: "Check this"
        case .info: "Good to know"
        }
    }

    private var rank: Int {
        switch self {
        case .danger: 0
        case .warning: 1
        case .info: 2
        }
    }

    public static func < (lhs: Severity, rhs: Severity) -> Bool { lhs.rank < rhs.rank }
}

public struct SecurityFinding: Identifiable, Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable {
        case launchItem, sshKey, profile, scheduledTask
    }

    public var id: String { kind.rawValue + ":" + (path ?? title) + (detailKey ?? "") }
    public let kind: Kind
    public let severity: Severity
    public let title: String
    public let summary: String
    /// Why it was flagged, one plain sentence each.
    public let reasons: [String]
    /// A readable version of any hidden script, never run.
    public let decoded: String?
    /// Servers and web addresses the item talks to.
    public let contacts: [String]
    public let path: String?
    /// Distinguishes several findings in one file, e.g. one per SSH key.
    public let detailKey: String?
    public let modified: Date?

    public init(kind: Kind, severity: Severity, title: String, summary: String, reasons: [String], decoded: String? = nil,
                contacts: [String] = [], path: String? = nil, detailKey: String? = nil, modified: Date? = nil) {
        self.kind = kind
        self.severity = severity
        self.title = title
        self.summary = summary
        self.reasons = reasons
        self.decoded = decoded
        self.contacts = contacts
        self.path = path
        self.detailKey = detailKey
        self.modified = modified
    }
}

public struct SecurityReport: Codable, Sendable {
    public struct Check: Codable, Sendable, Hashable {
        public let title: String
        public let detail: String

        public init(title: String, detail: String) {
            self.title = title
            self.detail = detail
        }
    }

    public let date: Date
    public let findings: [SecurityFinding]
    public let checks: [Check]
    /// The oldest entry in macOS's logs; activity before this can't be checked.
    public let logsReachBack: Date?

    public init(date: Date, findings: [SecurityFinding], checks: [Check], logsReachBack: Date?) {
        self.date = date
        self.findings = findings.sorted { ($0.severity, $0.title) < ($1.severity, $1.title) }
        self.checks = checks
        self.logsReachBack = logsReachBack
    }

    public var threats: [SecurityFinding] { findings.filter { $0.severity == .danger } }
}

/// Reads launch items, SSH keys, profiles and cron. Parses and decodes, never runs what it finds.
public struct SecurityScanner: Sendable {
    public var home: String
    public var launchFolders: [String]
    public var checkSignatures: Bool
    public var checkSystem: Bool

    public init(home: String = NSHomeDirectory(), launchFolders: [String]? = nil, checkSignatures: Bool = true, checkSystem: Bool = true) {
        self.home = home
        self.launchFolders = launchFolders ?? [home + "/Library/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons"]
        self.checkSignatures = checkSignatures
        self.checkSystem = checkSystem
    }

    public func scan() async -> SecurityReport {
        var findings: [SecurityFinding] = []
        var launchCount = 0
        for folder in launchFolders {
            let entries = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".plist") }
            for entry in entries where !entry.hasPrefix("com.apple.") {
                launchCount += 1
                if let finding = await LaunchItemAnalyzer.analyze(path: folder + "/" + entry, checkSignature: checkSignatures) {
                    findings.append(finding)
                }
            }
        }

        let remoteLogin = checkSystem ? await Self.remoteLoginIsOn() : false
        let keys = Self.sshKeyFindings(home: home, remoteLogin: remoteLogin)
        findings += keys

        var checks = [
            SecurityReport.Check(title: "Login items and launch agents", detail: launchCount == 0 ? "None installed besides Apple's own" : "\(launchCount) checked for hidden scripts, downloads and unsigned programs"),
            SecurityReport.Check(title: "SSH keys", detail: keys.isEmpty ? "No keys can sign in to this Mac" : "\(keys.count) can sign in; Remote Login is \(remoteLogin ? "on" : "off")"),
        ]
        var logs: Date?
        if checkSystem {
            let profiles = await Self.profileFindings()
            findings += profiles
            checks.append(.init(title: "Configuration profiles", detail: profiles.isEmpty ? "None installed" : "\(profiles.count) installed"))
            let cron = await Self.cronFindings()
            findings += cron
            checks.append(.init(title: "Scheduled tasks (cron)", detail: cron.isEmpty ? "None" : "\(cron.count) found"))
            logs = await Self.oldestLogEntry()
        }
        return SecurityReport(date: Date(), findings: findings, checks: checks, logsReachBack: logs)
    }

    // MARK: SSH

    static func sshKeyFindings(home: String, remoteLogin: Bool) -> [SecurityFinding] {
        let path = home + "/.ssh/authorized_keys"
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        let modified = DiskUsage.modified(path)
        return parseAuthorizedKeys(text).map { key in
            SecurityFinding(
                kind: .sshKey,
                severity: remoteLogin ? .warning : .info,
                title: "SSH key “\(key.comment)” can sign in",
                summary: "Anyone holding the matching private key can sign in to this Mac over SSH" + (remoteLogin ? "." : " once Remote Login is turned on."),
                reasons: remoteLogin ? ["Remote Login is on, so this key works right now."] : ["Remote Login is off, so it can't be used at the moment."],
                path: path,
                detailKey: key.fingerprint,
                modified: modified
            )
        }
    }

    struct AuthorizedKey: Equatable {
        let type: String
        let comment: String
        /// The end of the key, enough to tell keys apart.
        let fingerprint: String
        let line: String
    }

    static func parseAuthorizedKeys(_ text: String) -> [AuthorizedKey] {
        text.split(separator: "\n").compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
            let parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard let typeIndex = parts.firstIndex(where: { $0.hasPrefix("ssh-") || $0.hasPrefix("ecdsa-") || $0.hasPrefix("sk-") }),
                  parts.count > typeIndex + 1 else { return nil }
            let key = parts[typeIndex + 1]
            let comment = parts.count > typeIndex + 2 ? parts[(typeIndex + 2)...].joined(separator: " ") : "no name"
            return AuthorizedKey(type: parts[typeIndex], comment: comment, fingerprint: String(key.suffix(12)), line: line)
        }
    }

    static func remoteLoginIsOn() async -> Bool {
        let result = try? await Shell.run("/usr/bin/nc", ["-z", "-G", "1", "127.0.0.1", "22"], timeout: 5)
        return result?.status == 0
    }

    // MARK: Profiles and cron

    static func profileFindings() async -> [SecurityFinding] {
        guard let result = try? await Shell.run("/usr/bin/profiles", ["list"], timeout: 15) else { return [] }
        let lines = result.stdout.split(separator: "\n").map(String.init)
            .filter { $0.contains("profileIdentifier") || $0.contains("attribute: name") }
        return lines.map { line in
            SecurityFinding(
                kind: .profile, severity: .warning, title: "Configuration profile installed",
                summary: "Profiles can change network, certificate and security settings. Make sure you or your organisation installed it.",
                reasons: [line.trimmingCharacters(in: .whitespaces)]
            )
        }
    }

    static func cronFindings() async -> [SecurityFinding] {
        guard let result = try? await Shell.run("/usr/bin/crontab", ["-l"], timeout: 10), result.status == 0 else { return [] }
        return result.stdout.split(separator: "\n").map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.hasPrefix("#") }
            .map { line in
                let suspicious = LaunchItemAnalyzer.looksMalicious(line)
                return SecurityFinding(
                    kind: .scheduledTask, severity: suspicious.isEmpty ? .warning : .danger,
                    title: "Scheduled task (cron)",
                    summary: "Runs on a schedule. Developers rarely use cron on a Mac; make sure you added it.",
                    reasons: [line] + suspicious
                )
            }
    }

    // MARK: Logs

    /// Reads only until the first log line, since the full log can take minutes to print.
    static func oldestLogEntry() async -> Date? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/log")
                let start = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-120 * 24 * 3600)).prefix(10)
                process.arguments = ["show", "--style", "compact", "--start", String(start)]
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                guard (try? process.run()) != nil else { continuation.resume(returning: nil); return }
                var buffer = Data()
                let deadline = Date().addingTimeInterval(20)
                while Date() < deadline {
                    let chunk = pipe.fileHandleForReading.availableData
                    if chunk.isEmpty { break }
                    buffer.append(chunk)
                    if String(decoding: buffer, as: UTF8.self).split(separator: "\n").count >= 3 { break }
                }
                process.terminate()
                let lines = String(decoding: buffer, as: UTF8.self).split(separator: "\n")
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
                let date = lines.dropFirst().lazy.compactMap { formatter.date(from: String($0.prefix(19))) }.first
                continuation.resume(returning: date)
            }
        }
    }
}

/// Looks at one launch agent or daemon and explains anything suspicious about it.
public enum LaunchItemAnalyzer {
    public static func analyze(path: String, checkSignature: Bool = true) async -> SecurityFinding? {
        guard let data = FileManager.default.contents(atPath: path),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        let label = plist["Label"] as? String ?? (path as NSString).lastPathComponent
        let arguments = plist["ProgramArguments"] as? [String] ?? []
        let program = plist["Program"] as? String ?? arguments.first ?? ""
        let commandLine = ([program] + arguments.dropFirst()).joined(separator: " ")
        let keepAlive = (plist["KeepAlive"] as? Bool) == true || plist["KeepAlive"] is [String: Any]

        var danger: [String] = []
        var warnings: [String] = []
        var info: [String] = []

        let shells: Set = ["bash", "sh", "zsh", "dash", "ksh"]
        let runsShell = shells.contains((program as NSString).lastPathComponent) && arguments.contains("-c")
        if runsShell { warnings.append("Runs a shell command instead of an app.") }
        danger += looksMalicious(commandLine)
        if isRandomLooking(label) { warnings.append("Its name, \(label), looks randomly generated, a common way malware avoids being recognised.") }
        if keepAlive, runsShell { warnings.append("Restarts itself whenever it's stopped.") }
        if program.hasPrefix("/tmp/") || program.hasPrefix("/private/tmp/") || program.hasPrefix("/Users/Shared/")
            || program.split(separator: "/").contains(where: { $0.hasPrefix(".") }) {
            warnings.append("Runs a program from a temporary or hidden folder.")
        }
        if !program.isEmpty, !runsShell, !FileManager.default.fileExists(atPath: program) {
            info.append("Points to \((program as NSString).abbreviatingWithTildeInPath), which no longer exists. Usually left by an app you removed.")
        } else if checkSignature, !runsShell, FileManager.default.fileExists(atPath: program), !(await isSigned(program)) {
            warnings.append("Its program isn't signed by a known developer.")
        }

        let decoded = decodeHiddenScript(commandLine)
        let contacts = extractContacts(commandLine + "\n" + (decoded ?? ""))
        if let decoded {
            danger += looksMalicious(decoded).filter { !danger.contains($0) }
            if !contacts.isEmpty { danger.append("Its hidden script contacts \(contacts.prefix(3).joined(separator: ", "))\(contacts.count > 3 ? " and more" : "").") }
        }

        let severity: Severity
        let reasons: [String]
        if !danger.isEmpty {
            severity = .danger
            reasons = danger + warnings
        } else if !warnings.isEmpty {
            severity = .warning
            reasons = warnings
        } else if !info.isEmpty {
            severity = .info
            reasons = info
        } else {
            return nil
        }

        let systemWide = !path.hasPrefix(NSHomeDirectory())
        let summary: String = switch severity {
        case .danger: "A background item that hides code and runs it\(systemWide ? " for every user" : " every time you log in"). This is how macOS malware usually stays on a Mac."
        case .warning: "A background item that starts\(systemWide ? " with macOS" : " when you log in"). It isn't clearly harmful, but it's unusual."
        case .info: "A background item left behind; it can't run, so it's safe to remove."
        }
        return SecurityFinding(
            kind: .launchItem, severity: severity,
            title: severity == .danger ? "Hidden script runs at login: \(label)" : label,
            summary: summary, reasons: reasons, decoded: decoded, contacts: contacts,
            path: path, detailKey: label, modified: DiskUsage.modified(path)
        )
    }

    /// Plain-language reasons a command line behaves like malware.
    public static func looksMalicious(_ text: String) -> [String] {
        let lower = text.lowercased()
        var reasons: [String] = []
        if lower.contains("base64 -d") || lower.contains("base64 --decode") || lower.contains("b64decode") {
            reasons.append("Hides its real script with base64 encoding.")
        }
        if lower.range(of: #"(curl|wget)[^|;]*\|\s*(ba|z)?sh"#, options: .regularExpression) != nil
            || lower.range(of: #"(curl|wget)[^|;]*\|\s*osascript"#, options: .regularExpression) != nil {
            reasons.append("Downloads code from the internet and runs it straight away.")
        } else if lower.contains("| osascript") || lower.contains("|osascript") {
            reasons.append("Feeds generated code into AppleScript, which can control apps and read data.")
        }
        if lower.contains("character id") || lower.contains("ascii character") {
            reasons.append("Spells out text one character code at a time to hide what it does.")
        }
        return reasons
    }

    /// Labels like `com.dtrqmmvdjycjypll`: one long run of letters with almost no vowels.
    public static func isRandomLooking(_ label: String) -> Bool {
        guard let last = label.split(separator: ".").last, last.count >= 10, last.allSatisfy(\.isLetter) else { return false }
        let vowels = last.lowercased().filter { "aeiou".contains($0) }.count
        return Double(vowels) / Double(last.count) < 0.2
    }

    static func isSigned(_ path: String) async -> Bool {
        guard let result = try? await Shell.run("/usr/bin/codesign", ["--verify", "--strict", path], timeout: 20) else { return true }
        return result.status == 0
    }

    // MARK: Decoding

    /// Finds long base64 blobs, decodes them, and undoes character-code obfuscation. Text only; nothing runs.
    public static func decodeHiddenScript(_ text: String) -> String? {
        let pattern = try! NSRegularExpression(pattern: "[A-Za-z0-9+/=]{80,}")
        let range = NSRange(text.startIndex..., in: text)
        let decoded = pattern.matches(in: text, range: range).compactMap { match -> String? in
            guard let r = Range(match.range, in: text), let data = Data(base64Encoded: String(text[r])),
                  let string = String(data: data, encoding: .utf8) else { return nil }
            return deobfuscate(string)
        }
        return decoded.isEmpty ? nil : decoded.joined(separator: "\n\n")
    }

    /// `(character id 112) & "olygon"` → `"polygon"`, `string id {104, 105}` → `"hi"`.
    public static func deobfuscate(_ script: String) -> String {
        var text = script
        text = replace(#"\((?:character id|ASCII character) (\d+)\)"#, in: text) { groups in
            guard let code = Int(groups[1]), let scalar = Unicode.Scalar(code) else { return groups[0] }
            return "\"" + String(Character(scalar)).replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        text = replace(#"string id \{([0-9, ]+)\}"#, in: text) { groups in
            let characters = groups[1].split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)).flatMap(Unicode.Scalar.init) }
            return "\"" + String(String.UnicodeScalarView(characters)) + "\""
        }
        var previous = ""
        while previous != text {
            previous = text
            text = replace(#""((?:[^"\\]|\\.)*)" & "((?:[^"\\]|\\.)*)""#, in: text) { "\"" + $0[1] + $0[2] + "\"" }
            text = replace(#"\(\s*"((?:[^"\\]|\\.)*)"\s*\)"#, in: text) { "\"" + $0[1] + "\"" }
        }
        // Drop the random filler assignments malware pads itself with.
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { $0.range(of: #"^(set|property) _+[A-Za-z0-9]+ (to|:) ("[A-Za-z0-9]{6,24}"|[0-9 +*()]+)$"#, options: .regularExpression) == nil }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func replace(_ pattern: String, in text: String, with transform: ([String]) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        var result = ""
        var last = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let whole = Range(match.range, in: text) else { continue }
            let groups = (0..<match.numberOfRanges).map { index -> String in
                guard let r = Range(match.range(at: index), in: text) else { return "" }
                return String(text[r])
            }
            result += text[last..<whole.lowerBound] + transform(groups)
            last = whole.upperBound
        }
        return result + text[last...]
    }

    /// Web addresses and host names in a script, e.g. `polygon.drpc.org`.
    public static func extractContacts(_ text: String) -> [String] {
        let hosts = try! NSRegularExpression(pattern: #"(?:https?://)?((?:[a-z0-9-]+\.)+(?:com|org|net|io|dev|app|co|xyz|top|ru|cn|info|biz|me|cc|tk|site|online|live|community|invalid))\b"#, options: .caseInsensitive)
        var seen: [String] = []
        for match in hosts.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let r = Range(match.range(at: 1), in: text) else { continue }
            let host = text[r].lowercased()
            if !seen.contains(host) { seen.append(host) }
        }
        return seen
    }
}
