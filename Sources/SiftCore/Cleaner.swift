import Foundation

/// Moves things to the Trash and back. A protocol so tests can use a scratch folder instead of the real Trash.
public protocol Trasher: Sendable {
    /// Moves the item to the Trash and returns where it ended up.
    func trash(_ url: URL) throws -> URL
    /// Puts a trashed item back where it came from.
    func restore(_ trashed: URL, to original: URL) throws
    /// Removes a trashed item for good.
    func deletePermanently(_ url: URL) throws
}

/// The real Trash, through Finder's own mechanism, so items can also be put back from the Trash window.
public struct SystemTrasher: Trasher {
    public init() {}

    public func trash(_ url: URL) throws -> URL {
        var result: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &result)
        return (result as URL?) ?? url
    }

    public func restore(_ trashed: URL, to original: URL) throws {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: original.path) else { throw CleanupError.somethingIsAlreadyThere(original.path) }
        try fm.createDirectory(at: original.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: trashed, to: original)
    }

    public func deletePermanently(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }
}

public enum CleanupError: LocalizedError, Sendable {
    case somethingIsAlreadyThere(String)
    case noLongerInTrash(String)

    public var errorDescription: String? {
        switch self {
        case .somethingIsAlreadyThere(let path): "Something new is already at \((path as NSString).abbreviatingWithTildeInPath)."
        case .noLongerInTrash(let path): "\((path as NSString).lastPathComponent) is no longer in the Trash."
        }
    }
}

/// What one cleanup did, saved so it can be undone or finished later.
public struct CleanupRecord: Codable, Sendable, Identifiable {
    public struct Entry: Codable, Sendable, Hashable {
        public let title: String
        public let category: FindingCategory
        public let original: String
        /// Where the item went in the Trash; empty when a tool command cleaned it instead.
        public let trashed: String
        public let bytes: Int64
        /// The tool command that cleaned this item. Those can't be undone.
        public let command: String?

        public init(title: String, category: FindingCategory, original: String, trashed: String, bytes: Int64, command: String? = nil) {
            self.title = title
            self.category = category
            self.original = original
            self.trashed = trashed
            self.bytes = bytes
            self.command = command
        }

        public var wasTrashed: Bool { command == nil }
    }

    public struct Failure: Codable, Sendable, Hashable {
        public let title: String
        public let path: String
        public let reason: String

        public init(title: String, path: String, reason: String) {
            self.title = title
            self.path = path
            self.reason = reason
        }
    }

    public enum State: String, Codable, Sendable {
        /// Items are in the Trash and can be put back.
        case inTrash
        /// Items were put back.
        case undone
        /// Items were removed from the Trash; the space is free.
        case freed
    }

    public let id: UUID
    public let date: Date
    public var entries: [Entry]
    public var failures: [Failure]
    public var state: State
    /// A script for items only an administrator can remove; the person runs it with `sudo`.
    public var adminScript: String?
    /// What the admin script removes.
    public var adminItems: [Entry]

    public var bytes: Int64 { entries.reduce(0) { $0 + $1.bytes } }
    public var trashedBytes: Int64 { entries.filter(\.wasTrashed).reduce(0) { $0 + $1.bytes } }
    public var commandBytes: Int64 { entries.filter { !$0.wasTrashed }.reduce(0) { $0 + $1.bytes } }

    public init(id: UUID, date: Date, entries: [Entry], failures: [Failure], state: State,
                adminScript: String? = nil, adminItems: [Entry] = []) {
        self.id = id
        self.date = date
        self.entries = entries
        self.failures = failures
        self.state = state
        self.adminScript = adminScript
        self.adminItems = adminItems
    }
}

public struct Cleaner: Sendable {
    public typealias CommandRunner = @Sendable (_ executable: String, _ arguments: [String], _ environment: [String: String]) async throws -> CommandResult

    let trasher: any Trasher
    let logFolder: URL
    let scriptFolder: URL
    let runCommand: CommandRunner
    let locateTool: @Sendable (String) -> String?

    public init(
        trasher: any Trasher = SystemTrasher(),
        logFolder: URL? = nil,
        scriptFolder: URL? = nil,
        runCommand: CommandRunner? = nil,
        locateTool: (@Sendable (String) -> String?)? = nil
    ) {
        let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Sift", isDirectory: true)
        self.trasher = trasher
        self.logFolder = logFolder ?? support.appendingPathComponent("Cleanups", isDirectory: true)
        self.scriptFolder = scriptFolder ?? support.appendingPathComponent("Scripts", isDirectory: true)
        self.runCommand = runCommand ?? { executable, arguments, environment in
            try await Shell.run(executable, arguments, environment: environment, timeout: 900)
        }
        self.locateTool = locateTool ?? ToolLocator.find
    }

    /// Homebrew's package folders belong to the person on both Intel and Apple silicon Macs.
    static let homebrewCellars = ["/usr/local/Cellar", "/opt/homebrew/Cellar"]

    /// System-wide places only an administrator can change. Items here go into a script instead.
    static let adminRoots = [
        "/Library/Java/JavaVirtualMachines/", "/Library/Internet Plug-Ins/JavaAppletPlugin.plugin",
        "/Library/PreferencePanes/JavaControlPanel.prefPane", "/Library/LaunchAgents/", "/Library/LaunchDaemons/",
        "/Library/Application Support/Oracle",
    ]

    public static func needsAdmin(_ path: String) -> Bool {
        let standardized = (path as NSString).standardizingPath
        return adminRoots.contains { standardized.hasPrefix($0) || standardized == ($0 as NSString).standardizingPath }
    }

    /// Why a path must not be moved, or `nil` if it may. Checked again right before each move,
    /// because the disk can change between the scan and the cleanup.
    public static func refusal(for path: String, home: String) -> String? {
        let standardized = (path as NSString).standardizingPath
        let homePath = (home as NSString).standardizingPath
        let name = (standardized as NSString).lastPathComponent

        if let cellar = homebrewCellars.first(where: { standardized.hasPrefix($0 + "/") }) {
            // Only whole versions of a package: Cellar/<package>/<version>.
            let depth = standardized.dropFirst(cellar.count + 1).split(separator: "/").count
            guard depth == 2 else { return "Only whole package versions inside Homebrew's Cellar are removed." }
            return FileManager.default.fileExists(atPath: standardized) ? nil : "It's no longer there."
        }
        guard standardized.hasPrefix(homePath + "/") else { return "Only items inside your home folder are cleaned." }
        let relative = String(standardized.dropFirst(homePath.count + 1))
        if !relative.contains("/") { return "Top-level folders like \(name) are never removed." }
        if ["Library/Application Support", "Library/Caches", "Library/Preferences", "Library/Containers", "Library/Developer"].contains(relative) {
            return "\(relative) itself is never removed, only items inside it."
        }
        if standardized.split(separator: "/").contains(".git") { return "Nothing inside a Git repository's .git folder is touched." }
        if name.hasPrefix(".env") { return "Environment files are never touched." }
        guard FileManager.default.fileExists(atPath: standardized) else { return "It's no longer there." }
        return nil
    }

    /// Cleans every finding: with its tool's own command where there is one, by moving it to
    /// the Trash otherwise, and into a reviewable admin script when only an administrator can.
    public func clean(
        _ findings: [Finding],
        home: String = NSHomeDirectory(),
        progress: @escaping @Sendable (Int) async -> Void = { _ in }
    ) async -> CleanupRecord {
        var record = CleanupRecord(id: UUID(), date: Date(), entries: [], failures: [], state: .inTrash)
        var adminPaths: [(Finding, String)] = []

        for (index, finding) in findings.enumerated() {
            if let command = finding.cleanupCommand, let executable = locateTool(command.tool) {
                await runToolCleanup(finding, command: command, executable: executable, home: home, into: &record)
            } else {
                let share = finding.bytes / Int64(max(finding.paths.count, 1))
                for path in finding.paths {
                    if Self.needsAdmin(path) {
                        adminPaths.append((finding, path))
                        continue
                    }
                    if let reason = Self.refusal(for: path, home: home) {
                        record.failures.append(.init(title: finding.title, path: path, reason: reason))
                        continue
                    }
                    do {
                        let trashed = try trasher.trash(URL(fileURLWithPath: path))
                        record.entries.append(.init(title: finding.title, category: finding.category, original: path, trashed: trashed.path, bytes: share))
                    } catch {
                        record.failures.append(.init(title: finding.title, path: path, reason: Self.explain(error)))
                    }
                }
            }
            await progress(index + 1)
        }

        if !adminPaths.isEmpty {
            record.adminItems = adminPaths.map { finding, path in
                .init(title: finding.title, category: finding.category, original: path, trashed: "",
                      bytes: finding.bytes / Int64(max(finding.paths.count, 1)))
            }
            record.adminScript = writeAdminScript(paths: adminPaths.map(\.1), id: record.id)?.path
        }
        save(record)
        return record
    }

    /// Runs a tool's own clean-up and records how much it actually freed.
    private func runToolCleanup(_ finding: Finding, command: CleanupCommand, executable: String, home: String, into record: inout CleanupRecord) async {
        let before = await finding.paths.asyncReduce(Int64(0)) { $0 + (await DiskUsage.bytes(of: $1)) }
        do {
            let result = try await runCommand(executable, command.arguments, ToolLocator.environment(home: home))
            guard result.status == 0 else {
                let detail = (result.stderr.isEmpty ? result.stdout : result.stderr)
                    .split(separator: "\n").last.map(String.init) ?? "exit code \(result.status)"
                record.failures.append(.init(title: finding.title, path: command.display, reason: "\(command.display) failed: \(detail)"))
                return
            }
            let after = await finding.paths.asyncReduce(Int64(0)) { $0 + (await DiskUsage.bytes(of: $1)) }
            record.entries.append(.init(title: finding.title, category: finding.category, original: finding.paths.first ?? "",
                                        trashed: "", bytes: max(before - after, 0), command: command.display))
        } catch {
            record.failures.append(.init(title: finding.title, path: command.display, reason: "\(command.display) didn't finish: \(error.localizedDescription)"))
        }
    }

    /// A plain script listing exactly what it removes, so the person can read it before running it.
    func writeAdminScript(paths: [String], id: UUID) -> URL? {
        var lines = [
            "#!/bin/bash",
            "# Written by Sift. Removes items only an administrator can remove.",
            "# Read it, then run:  sudo bash \"$0\"",
            "set -u",
            "[ \"$(id -u)\" -eq 0 ] || { echo \"Run with sudo\"; exit 1; }",
            "",
        ]
        for path in paths {
            let quoted = Shell.quote(path)
            if path.hasSuffix(".plist"), path.contains("/Launch") {
                lines.append("launchctl bootout system \(quoted) 2>/dev/null")
            }
            lines.append("rm -rf -- \(quoted) && echo \"Removed \(path.replacingOccurrences(of: "\"", with: ""))\"")
        }
        lines.append("")
        do {
            try FileManager.default.createDirectory(at: scriptFolder, withIntermediateDirectories: true)
            let url = scriptFolder.appendingPathComponent("admin-cleanup-\(id.uuidString.prefix(8)).sh")
            try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    /// Puts everything from a cleanup back where it was.
    public func undo(_ record: CleanupRecord) -> CleanupRecord {
        var updated = record
        updated.failures = []
        for entry in record.entries where entry.wasTrashed {
            do {
                guard FileManager.default.fileExists(atPath: entry.trashed) else { throw CleanupError.noLongerInTrash(entry.trashed) }
                try trasher.restore(URL(fileURLWithPath: entry.trashed), to: URL(fileURLWithPath: entry.original))
            } catch {
                updated.failures.append(.init(title: entry.title, path: entry.original, reason: Self.explain(error)))
            }
        }
        updated.state = .undone
        save(updated)
        return updated
    }

    /// Removes this cleanup's items from the Trash, leaving everything else in the Trash alone.
    public func freeSpace(_ record: CleanupRecord) -> CleanupRecord {
        var updated = record
        updated.failures = []
        for entry in record.entries where entry.wasTrashed && FileManager.default.fileExists(atPath: entry.trashed) {
            do {
                try trasher.deletePermanently(URL(fileURLWithPath: entry.trashed))
            } catch {
                updated.failures.append(.init(title: entry.title, path: entry.trashed, reason: Self.explain(error)))
            }
        }
        updated.state = .freed
        save(updated)
        return updated
    }

    func save(_ record: CleanupRecord) {
        try? FileManager.default.createDirectory(at: logFolder, withIntermediateDirectories: true)
        let url = logFolder.appendingPathComponent(record.id.uuidString + ".json")
        try? ReportExporter.encoder.encode(record).write(to: url, options: .atomic)
    }

    static func explain(_ error: Error) -> String {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain, [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains(nsError.code) {
            return "macOS protects this folder. Move it to the Trash in Finder instead."
        }
        return error.localizedDescription
    }
}

/// Finds developer tools the way a terminal would, without depending on Sift's own PATH,
/// which is minimal when launched from Finder.
public enum ToolLocator {
    static func searchFolders(home: String = NSHomeDirectory()) -> [String] {
        let nvm = ((try? FileManager.default.contentsOfDirectory(atPath: home + "/.nvm/versions/node")) ?? [])
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            .map { home + "/.nvm/versions/node/\($0)/bin" }
        return ["/opt/homebrew/bin", "/usr/local/bin"] + nvm
            + [home + "/Library/pnpm", home + "/.local/bin", home + "/.cargo/bin", home + "/.bun/bin", "/usr/bin", "/bin"]
    }

    public static func find(_ tool: String) -> String? {
        Shell.firstExecutable(searchFolders().map { $0 + "/" + tool })
    }

    /// What a tool needs to run: a PATH with the same folders (npm and pnpm need node), and HOME.
    public static func environment(home: String) -> [String: String] {
        ["HOME": home, "PATH": (searchFolders(home: home) + ["/usr/sbin", "/sbin"]).joined(separator: ":"),
         "HOMEBREW_NO_AUTO_UPDATE": "1", "HOMEBREW_NO_ANALYTICS": "1", "NO_COLOR": "1"]
    }
}

extension Sequence {
    func asyncReduce<Result>(_ initial: Result, _ next: (Result, Element) async -> Result) async -> Result {
        var result = initial
        for element in self { result = await next(result, element) }
        return result
    }
}
