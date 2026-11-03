import Foundation

/// What happened when Sift dealt with a security finding.
public enum RemediationResult: Sendable, Equatable {
    /// Stopped and moved to the Trash; a copy is kept in Sift's quarantine folder.
    case removed(quarantined: String)
    /// Needs an administrator; written into a script the person reads and runs.
    case script(path: String)
    /// Sift can't fix this one; the person follows the steps shown.
    case manual(String)
    case failed(String)
}

/// Stops and removes what the security audit flags. Never runs anything it found; only
/// `launchctl bootout` for the item's own label.
public struct SecurityRemediator: Sendable {
    let home: String
    let trasher: any Trasher
    let quarantine: URL
    let cleaner: Cleaner
    let runCommand: Cleaner.CommandRunner

    public init(
        home: String = NSHomeDirectory(),
        trasher: any Trasher = SystemTrasher(),
        supportFolder: URL? = nil,
        runCommand: Cleaner.CommandRunner? = nil
    ) {
        let support = supportFolder ?? URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Sift", isDirectory: true)
        self.home = home
        self.trasher = trasher
        self.quarantine = support.appendingPathComponent("Quarantine", isDirectory: true)
        self.cleaner = Cleaner(trasher: trasher, logFolder: support.appendingPathComponent("Cleanups"), scriptFolder: support.appendingPathComponent("Scripts"))
        self.runCommand = runCommand ?? { executable, arguments, _ in
            try await Shell.run(executable, arguments, timeout: 30)
        }
    }

    public func fix(_ finding: SecurityFinding) async -> RemediationResult {
        switch finding.kind {
        case .launchItem: await removeLaunchItem(finding)
        case .sshKey: removeKey(finding)
        case .profile: .manual("Open System Settings › General › Device Management, select the profile and click the minus button.")
        case .scheduledTask: .manual("In Terminal, run crontab -e and delete the line, or crontab -r to remove every scheduled task.")
        }
    }

    private func removeLaunchItem(_ finding: SecurityFinding) async -> RemediationResult {
        guard let path = finding.path else { return .failed("Sift doesn't know where this item is.") }
        // System-wide items are only listed in a script; Sift itself can't and shouldn't change them.
        guard path.hasPrefix(home + "/Library/LaunchAgents/") else {
            guard let script = cleaner.writeAdminScript(paths: [path], id: UUID()) else {
                return .failed("Couldn't write the script to remove it.")
            }
            return .script(path: script.path)
        }
        guard FileManager.default.fileExists(atPath: path) else { return .failed("It's already gone.") }
        // Stop it first so it can't recreate its file; it may already be stopped.
        if let label = finding.detailKey {
            _ = try? await runCommand("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"], [:])
        }
        do {
            try FileManager.default.createDirectory(at: quarantine, withIntermediateDirectories: true)
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let copy = quarantine.appendingPathComponent(stamp + "-" + (path as NSString).lastPathComponent)
            try FileManager.default.copyItem(atPath: path, toPath: copy.path)
            _ = try trasher.trash(URL(fileURLWithPath: path))
            return .removed(quarantined: copy.path)
        } catch {
            return .failed(Cleaner.explain(error))
        }
    }

    /// Removes one key's line from authorized_keys after saving a backup next to it.
    private func removeKey(_ finding: SecurityFinding) -> RemediationResult {
        guard let path = finding.path, let fingerprint = finding.detailKey,
              let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            return .failed("Couldn't read \((finding.path ?? "authorized_keys") as NSString).")
        }
        let keys = SecurityScanner.parseAuthorizedKeys(text).filter { $0.fingerprint == fingerprint }
        guard !keys.isEmpty else { return .failed("That key is no longer in the file.") }
        let remove = Set(keys.map(\.line))
        let kept = text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !remove.contains($0.trimmingCharacters(in: .whitespaces)) }
            .joined(separator: "\n")
        do {
            let backup = path + ".sift-backup-" + String(Int(Date().timeIntervalSince1970))
            try FileManager.default.copyItem(atPath: path, toPath: backup)
            try kept.write(toFile: path, atomically: true, encoding: .utf8)
            // sshd ignores keys files other people can write to.
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
            return .removed(quarantined: backup)
        } catch {
            return .failed(Cleaner.explain(error))
        }
    }
}
