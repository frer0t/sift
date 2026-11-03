import Foundation

public struct ToolchainScanner: Scanner {
    public let category = FindingCategory.toolchain

    public init() {}

    public func scan(_ context: ScanContext) async -> ScanOutput {
        var output = ScanOutput()
        async let brew = homebrewDuplicates()
        async let java = javaVersions()
        async let node = nodeVersions(home: context.home)
        async let ruby = rubyManagers(home: context.home)
        async let path = deadPathEntries(home: context.home)
        for part in await [brew, java, node, ruby, path] {
            output.findings += part.findings
            output.notes += part.notes
        }
        return output
    }

    // MARK: Homebrew

    func homebrewDuplicates() async -> ScanOutput {
        var output = ScanOutput()
        guard let brew = Shell.firstExecutable(["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]) else { return output }
        let prefix = (((brew as NSString).deletingLastPathComponent) as NSString).deletingLastPathComponent
        let env = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOMEBREW_NO_AUTO_UPDATE": "1", "HOMEBREW_NO_ANALYTICS": "1"]
        guard let listed = try? await Shell.run(brew, ["list", "--versions"], environment: env, timeout: 60) else {
            output.notes.append("Couldn't ask Homebrew for installed versions.")
            return output
        }
        let cellar = prefix + "/Cellar"
        for (formula, versions) in Self.parseBrewVersions(listed.stdout) where versions.count > 1 {
            let linked = (try? FileManager.default.destinationOfSymbolicLink(atPath: prefix + "/opt/" + formula)).map { ($0 as NSString).lastPathComponent }
            let current = linked ?? versions.sorted().last ?? ""
            let old = versions.filter { $0 != current }
            let paths = old.map { cellar + "/" + formula + "/" + $0 }
            let bytes = await DiskUsage.bytes(of: paths).values.reduce(0, +)
            output.findings.append(Finding(
                category: category,
                title: "\(formula): \(old.count) old \(old.count == 1 ? "version" : "versions")",
                detail: "In use: \(current). Old: \(old.joined(separator: ", ")). `brew cleanup` skips old versions while a newer release is available but not installed, so they can pile up.",
                paths: paths,
                bytes: bytes,
                safety: .review,
                command: "brew cleanup --prune=all " + formula
            ))
        }
        return output
    }

    /// `brew list --versions` prints `name v1 v2 …` per line.
    static func parseBrewVersions(_ text: String) -> [(String, [String])] {
        text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ").map(String.init)
            guard let name = parts.first, parts.count > 1 else { return nil }
            return (name, Array(parts.dropFirst()))
        }
    }

    // MARK: Java

    func javaVersions() async -> ScanOutput {
        var output = ScanOutput()
        let fm = FileManager.default
        let jvmRoot = "/Library/Java/JavaVirtualMachines"
        let jdks = ((try? fm.contentsOfDirectory(atPath: jvmRoot)) ?? []).filter { $0.hasSuffix(".jdk") }.map { jvmRoot + "/" + $0 }
        let plugin = "/Library/Internet Plug-Ins/JavaAppletPlugin.plugin"
        let hasPlugin = fm.fileExists(atPath: plugin)

        if jdks.count > 1 {
            let bytes = await DiskUsage.bytes(of: jdks).values.reduce(0, +)
            output.findings.append(Finding(
                category: category,
                title: "\(jdks.count) Java versions installed",
                detail: "Most projects need one JDK. `/usr/libexec/java_home -V` shows which is the default. Removing a JDK needs an administrator password.",
                paths: jdks,
                bytes: bytes,
                safety: .review,
                command: "/usr/libexec/java_home -V"
            ))
        }
        if hasPlugin {
            let parts = [plugin, "/Library/PreferencePanes/JavaControlPanel.prefPane", "/Library/LaunchAgents/com.oracle.java.Java-Updater.plist"].filter { fm.fileExists(atPath: $0) }
            output.findings.append(Finding(
                category: category,
                title: "Oracle Java browser plugin and updater",
                detail: "An old Java 8 runtime with a Settings panel and a background updater. Browsers stopped supporting it years ago.",
                paths: parts,
                bytes: await DiskUsage.bytes(of: plugin),
                safety: .review
            ))
        }
        return output
    }

    // MARK: Node and Ruby

    func nodeVersions(home: String) async -> ScanOutput {
        var output = ScanOutput()
        let root = home + "/.nvm/versions/node"
        let versions = ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []).filter { $0.hasPrefix("v") }
        guard versions.count > 1 else { return output }
        let paths = versions.sorted().map { root + "/" + $0 }
        output.findings.append(Finding(
            category: category,
            title: "\(versions.count) Node versions in nvm",
            detail: "Installed: \(versions.sorted().joined(separator: ", ")). Keep the ones your projects' .nvmrc files ask for.",
            paths: paths,
            bytes: await DiskUsage.bytes(of: paths).values.reduce(0, +),
            safety: .review,
            command: "nvm ls"
        ))
        return output
    }

    func rubyManagers(home: String) async -> ScanOutput {
        var output = ScanOutput()
        let managers = [("rbenv", home + "/.rbenv"), ("RVM", home + "/.rvm"), ("asdf", home + "/.asdf")].filter { DiskUsage.exists($0.1) }
        guard managers.count > 1 else { return output }
        let paths = managers.map(\.1)
        output.findings.append(Finding(
            category: category,
            title: "\(managers.count) Ruby version managers",
            detail: "\(managers.map(\.0).joined(separator: " and ")) are both installed. They fight over which Ruby runs; keep one.",
            paths: paths,
            bytes: await DiskUsage.bytes(of: paths).values.reduce(0, +),
            safety: .review
        ))
        return output
    }

    // MARK: PATH

    /// Starts a fresh login shell the way Terminal does and checks every PATH folder exists.
    func deadPathEntries(home: String) async -> ScanOutput {
        var output = ScanOutput()
        let env = ["HOME": home, "USER": NSUserName(), "LOGNAME": NSUserName(), "SHELL": "/bin/zsh", "TERM": "xterm-256color", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        guard let result = try? await Shell.run("/bin/zsh", ["-l", "-i", "-c", "print -rl -- $path"], environment: env, timeout: 20) else {
            output.notes.append("Couldn't start a test shell to check PATH.")
            return output
        }
        // Folders listed twice are harmless (Homebrew's setup re-adds /usr/local/bin), so only missing ones count.
        let missing = Self.missingPathFolders(result.stdout.split(separator: "\n").map(String.init))
        guard !missing.isEmpty else { return output }
        let detail = "\(missing.count) PATH \(missing.count == 1 ? "folder doesn't" : "folders don't") exist: "
            + missing.joined(separator: ", ")
            + ". They come from lines in your shell startup files, usually left by tools you removed."
        output.findings.append(Finding(
            category: category,
            title: "PATH entries that point nowhere",
            detail: detail,
            paths: [".zshrc", ".zprofile"].map { home + "/" + $0 }.filter(DiskUsage.exists),
            bytes: 0,
            safety: .review
        ))
        return output
    }

    /// Only lines that look like folders count; startup files sometimes print other text.
    static func missingPathFolders(_ lines: [String]) -> [String] {
        var seen: Set<String> = []
        return lines.filter { line in
            // macOS adds these cryptex folders itself and they're often absent; not the user's doing.
            line.hasPrefix("/") && !line.contains("com.apple.security.cryptexd") && !DiskUsage.exists(line) && seen.insert(line).inserted
        }
    }
}
