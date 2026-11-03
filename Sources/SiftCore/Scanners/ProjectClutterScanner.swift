import Foundation

/// A folder name that marks rebuildable project output, and the files that prove it.
public struct ClutterRule: Sendable {
    public let name: String
    /// A sibling file, one of which must exist next to the folder (e.g. `package.json` beside `node_modules`).
    public let siblingMarkers: [String]
    /// A file that must exist inside the folder instead (e.g. `pyvenv.cfg` in a virtualenv).
    public let insideMarker: String?
    public let what: String
    /// Used when git can't tell us whether the folder is ignored.
    public let defaultSafety: Safety

    func matches(folder: URL) -> Bool {
        let fm = FileManager.default
        if let insideMarker {
            return fm.fileExists(atPath: folder.appendingPathComponent(insideMarker).path)
        }
        let parent = folder.deletingLastPathComponent()
        return siblingMarkers.contains { fm.fileExists(atPath: parent.appendingPathComponent($0).path) }
    }
}

public struct ProjectClutterScanner: Scanner {
    public let category = FindingCategory.projectClutter
    public var maxDepth = 8
    public var minimumBytes: Int64 = 1_000_000

    public init() {}

    static let js = ["package.json"]
    public static let rules: [ClutterRule] = [
        ClutterRule(name: "node_modules", siblingMarkers: js, insideMarker: nil, what: "Installed JavaScript packages.", defaultSafety: .rebuildable),
        ClutterRule(name: ".next", siblingMarkers: js, insideMarker: nil, what: "Next.js build output and cache.", defaultSafety: .rebuildable),
        ClutterRule(name: ".turbo", siblingMarkers: js, insideMarker: nil, what: "Turborepo cache.", defaultSafety: .rebuildable),
        ClutterRule(name: ".expo", siblingMarkers: js + ["app.json"], insideMarker: nil, what: "Expo local cache.", defaultSafety: .rebuildable),
        ClutterRule(name: ".nuxt", siblingMarkers: js, insideMarker: nil, what: "Nuxt build output.", defaultSafety: .rebuildable),
        ClutterRule(name: ".svelte-kit", siblingMarkers: js, insideMarker: nil, what: "SvelteKit build output.", defaultSafety: .rebuildable),
        ClutterRule(name: ".parcel-cache", siblingMarkers: js, insideMarker: nil, what: "Parcel cache.", defaultSafety: .rebuildable),
        ClutterRule(name: "dist", siblingMarkers: js, insideMarker: nil, what: "Build output.", defaultSafety: .review),
        ClutterRule(name: "build", siblingMarkers: js + ["build.gradle", "build.gradle.kts"], insideMarker: nil, what: "Build output.", defaultSafety: .review),
        ClutterRule(name: "coverage", siblingMarkers: js, insideMarker: nil, what: "Test coverage reports.", defaultSafety: .review),
        ClutterRule(name: "target", siblingMarkers: ["Cargo.toml", "pom.xml"], insideMarker: nil, what: "Rust or Maven build output.", defaultSafety: .review),
        ClutterRule(name: "Pods", siblingMarkers: ["Podfile"], insideMarker: nil, what: "CocoaPods dependencies.", defaultSafety: .rebuildable),
        ClutterRule(name: ".build", siblingMarkers: ["Package.swift"], insideMarker: nil, what: "Swift package build output.", defaultSafety: .rebuildable),
        ClutterRule(name: ".gradle", siblingMarkers: ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"], insideMarker: nil, what: "Gradle project cache.", defaultSafety: .rebuildable),
        ClutterRule(name: ".dart_tool", siblingMarkers: ["pubspec.yaml"], insideMarker: nil, what: "Dart and Flutter tool cache.", defaultSafety: .rebuildable),
        ClutterRule(name: ".venv", siblingMarkers: [], insideMarker: "pyvenv.cfg", what: "Python virtual environment.", defaultSafety: .rebuildable),
        ClutterRule(name: "venv", siblingMarkers: [], insideMarker: "pyvenv.cfg", what: "Python virtual environment.", defaultSafety: .rebuildable),
    ]

    struct Hit: Sendable {
        let path: String
        let rule: ClutterRule
        let project: String
    }

    public func scan(_ context: ScanContext) async -> ScanOutput {
        var output = ScanOutput()
        let hits = context.projectRoots.flatMap { Self.find(in: $0, maxDepth: maxDepth) }
        let sizes = await DiskUsage.bytes(of: hits.map(\.path))

        for hit in hits {
            let bytes = sizes[hit.path] ?? 0
            guard bytes >= minimumBytes else { continue }
            let ignored = await Self.isGitIgnored(hit.path)
            let safety: Safety = switch ignored {
            case true?: .rebuildable
            case false?: .review
            case nil: hit.rule.defaultSafety
            }
            var detail = hit.rule.what + " " + Self.rebuildHint(for: hit, roots: context.projectRoots)
            if ignored == false {
                detail += " Git tracks this folder, so check before removing it."
            }
            output.findings.append(Finding(
                category: category,
                title: "\(hit.rule.name) in \(Self.projectLabel(hit.project, roots: context.projectRoots))",
                detail: detail,
                paths: [hit.path],
                bytes: bytes,
                safety: safety,
                command: "rm -rf " + Shell.quote(hit.path),
                modified: Self.projectLastChanged(hit.project)
            ))
        }
        return output
    }

    /// Walks the tree once, stopping at every match so nested folders aren't counted twice.
    static func find(in root: String, maxDepth: Int) -> [Hit] {
        let rootURL = URL(fileURLWithPath: root)
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let walker = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) else {
            return []
        }
        let rulesByName = Dictionary(rules.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let rootDepth = rootURL.pathComponents.count
        var hits: [Hit] = []

        while let url = walker.nextObject() as? URL {
            let values = try? url.resourceValues(forKeys: Set(keys))
            guard values?.isDirectory == true, values?.isSymbolicLink != true else { continue }
            let name = url.lastPathComponent
            if name == ".git" || name.hasSuffix(".app") || name.hasSuffix(".xcodeproj") {
                walker.skipDescendants()
                continue
            }
            if url.pathComponents.count - rootDepth >= maxDepth {
                walker.skipDescendants()
                continue
            }
            guard let rule = rulesByName[name], rule.matches(folder: url) else { continue }
            hits.append(Hit(path: url.path, rule: rule, project: url.deletingLastPathComponent().path))
            walker.skipDescendants()
        }
        return hits
    }

    /// `true` if git ignores the folder, `false` if git tracks it, `nil` if it isn't in a repository.
    static func isGitIgnored(_ path: String) async -> Bool? {
        let parent = (path as NSString).deletingLastPathComponent
        let name = (path as NSString).lastPathComponent
        guard let result = try? await Shell.run("/usr/bin/git", ["-C", parent, "check-ignore", "-q", name], timeout: 20) else {
            return nil
        }
        switch result.status {
        case 0: return true
        case 1: return false
        default: return nil
        }
    }

    static func rebuildHint(for hit: Hit, roots: [String]) -> String {
        switch hit.rule.name {
        case "node_modules":
            return "Rebuild with `\(installCommand(near: hit.project, roots: roots))`."
        case "Pods": return "Rebuild with `pod install`."
        case ".build": return "Rebuilt by `swift build`."
        case "target": return "Rebuilt by `cargo build` or `mvn package`."
        case ".venv", "venv": return "Recreate with `python3 -m venv` and reinstall requirements."
        default: return "Rebuilt on the next build or dev run."
        }
    }

    /// Finds the lockfile in the project or a parent (monorepos keep it at the root).
    static func installCommand(near project: String, roots: [String]) -> String {
        let lockfiles = [("pnpm-lock.yaml", "pnpm install"), ("yarn.lock", "yarn install"), ("bun.lockb", "bun install"), ("bun.lock", "bun install"), ("package-lock.json", "npm install")]
        var folder = project
        while true {
            for (file, command) in lockfiles where DiskUsage.exists(folder + "/" + file) {
                return command
            }
            if roots.contains(folder) || folder == "/" { break }
            folder = (folder as NSString).deletingLastPathComponent
        }
        return "npm install"
    }

    /// Names a project by its repository, so monorepo packages read `asynx/apps/web` instead of just `web`.
    static func projectLabel(_ project: String, roots: [String]) -> String {
        var folder = project
        while !roots.contains(folder), folder != "/" {
            if DiskUsage.exists(folder + "/.git") {
                let repo = (folder as NSString).lastPathComponent
                guard folder != project else { return repo }
                return repo + "/" + String(project.dropFirst(folder.count + 1))
            }
            folder = (folder as NSString).deletingLastPathComponent
        }
        return (project as NSString).lastPathComponent
    }

    /// Git's index changes on every commit, checkout or add, so it's a good "last worked on" date.
    static func projectLastChanged(_ project: String) -> Date? {
        var folder = project
        for _ in 0..<4 {
            if let date = DiskUsage.modified(folder + "/.git/index") { return date }
            folder = (folder as NSString).deletingLastPathComponent
        }
        return DiskUsage.modified(project)
    }
}
