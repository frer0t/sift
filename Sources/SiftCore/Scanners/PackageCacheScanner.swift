import Foundation

/// A cache kept by a package manager or developer tool, and the tool's own way to clear it.
public struct CacheLocation: Sendable {
    public let name: String
    /// Relative to the home folder.
    public let path: String
    public let what: String
    public let command: String
    public let safety: Safety
    /// The tool's own clean-up, run instead of the Trash when the tool is installed.
    public var cleanup: CleanupCommand? = nil
}

public struct PackageCacheScanner: Scanner {
    public let category = FindingCategory.packageCaches
    public var minimumBytes: Int64 = 1_000_000

    public init() {}

    public static let locations: [CacheLocation] = [
        CacheLocation(name: "pnpm store", path: "Library/pnpm/store", what: "Every package version any project has installed. Shared through hard links, so it shrinks most after you delete node_modules folders.", command: "pnpm store prune", safety: .rebuildable, cleanup: .init(tool: "pnpm", arguments: ["store", "prune"])),
        CacheLocation(name: "pnpm cache", path: "Library/Caches/pnpm", what: "Package metadata cache.", command: "rm -rf ~/Library/Caches/pnpm", safety: .rebuildable),
        CacheLocation(name: "npm cache", path: ".npm/_cacache", what: "Downloaded npm packages.", command: "npm cache clean --force", safety: .rebuildable, cleanup: .init(tool: "npm", arguments: ["cache", "clean", "--force"])),
        CacheLocation(name: "npx cache", path: ".npm/_npx", what: "Packages fetched by npx.", command: "rm -rf ~/.npm/_npx", safety: .rebuildable),
        CacheLocation(name: "Yarn cache", path: "Library/Caches/Yarn", what: "Yarn 1 package cache.", command: "yarn cache clean", safety: .rebuildable, cleanup: .init(tool: "yarn", arguments: ["cache", "clean"])),
        CacheLocation(name: "Yarn Berry cache", path: ".yarn/berry/cache", what: "Yarn 2+ global cache.", command: "rm -rf ~/.yarn/berry/cache", safety: .rebuildable),
        CacheLocation(name: "Bun cache", path: ".bun/install/cache", what: "Bun package cache.", command: "bun pm cache rm", safety: .rebuildable, cleanup: .init(tool: "bun", arguments: ["pm", "cache", "rm"])),
        CacheLocation(name: "Gradle caches", path: ".gradle/caches", what: "Gradle dependencies and build cache.", command: "rm -rf ~/.gradle/caches", safety: .rebuildable),
        CacheLocation(name: "Gradle wrappers", path: ".gradle/wrapper/dists", what: "Downloaded Gradle versions.", command: "rm -rf ~/.gradle/wrapper/dists", safety: .rebuildable),
        CacheLocation(name: "Maven repository", path: ".m2/repository", what: "Downloaded Java libraries.", command: "rm -rf ~/.m2/repository", safety: .rebuildable),
        CacheLocation(name: "pip cache", path: "Library/Caches/pip", what: "Downloaded Python packages.", command: "pip3 cache purge", safety: .rebuildable, cleanup: .init(tool: "pip3", arguments: ["cache", "purge"])),
        CacheLocation(name: "uv cache", path: ".cache/uv", what: "uv's Python package cache.", command: "uv cache clean", safety: .rebuildable, cleanup: .init(tool: "uv", arguments: ["cache", "clean"])),
        CacheLocation(name: "Cargo registry", path: ".cargo/registry", what: "Downloaded Rust crates.", command: "rm -rf ~/.cargo/registry/cache", safety: .rebuildable),
        CacheLocation(name: "Go build cache", path: "Library/Caches/go-build", what: "Compiled Go packages.", command: "go clean -cache", safety: .rebuildable, cleanup: .init(tool: "go", arguments: ["clean", "-cache"])),
        CacheLocation(name: "CocoaPods cache", path: "Library/Caches/CocoaPods", what: "Downloaded pods.", command: "pod cache clean --all", safety: .rebuildable, cleanup: .init(tool: "pod", arguments: ["cache", "clean", "--all"])),
        CacheLocation(name: "Homebrew downloads", path: "Library/Caches/Homebrew/downloads", what: "Installers for packages already installed.", command: "brew cleanup --prune=all", safety: .rebuildable, cleanup: .init(tool: "brew", arguments: ["cleanup", "--prune=all"])),
        CacheLocation(name: "Playwright browsers", path: "Library/Caches/ms-playwright", what: "Browsers downloaded for Playwright tests. Downloaded again on the next test run.", command: "npx playwright uninstall --all", safety: .rebuildable),
        CacheLocation(name: "TypeScript cache", path: "Library/Caches/typescript", what: "Type definitions fetched by editors.", command: "rm -rf ~/Library/Caches/typescript", safety: .rebuildable),
        CacheLocation(name: "node-gyp headers", path: "Library/Caches/node-gyp", what: "Node headers for native modules.", command: "rm -rf ~/Library/Caches/node-gyp", safety: .rebuildable),
        CacheLocation(name: "Deno cache", path: "Library/Caches/deno", what: "Deno modules.", command: "rm -rf ~/Library/Caches/deno", safety: .rebuildable),
        CacheLocation(name: "Xcode DerivedData", path: "Library/Developer/Xcode/DerivedData", what: "Xcode build products and indexes.", command: "rm -rf ~/Library/Developer/Xcode/DerivedData", safety: .rebuildable),
        CacheLocation(name: "Xcode device support", path: "Library/Developer/Xcode/iOS DeviceSupport", what: "Symbols copied from connected iPhones. Copied again when a device connects.", command: "rm -rf ~/Library/Developer/Xcode/iOS\\ DeviceSupport", safety: .rebuildable),
        CacheLocation(name: "Xcode archives", path: "Library/Developer/Xcode/Archives", what: "App builds you archived for release. Keep the ones you may need to debug.", command: "open ~/Library/Developer/Xcode/Archives", safety: .review),
        CacheLocation(name: "Simulator caches", path: "Library/Developer/CoreSimulator/Caches", what: "Simulator runtime caches.", command: "xcrun simctl delete unavailable", safety: .rebuildable, cleanup: .init(tool: "xcrun", arguments: ["simctl", "delete", "unavailable"])),
        CacheLocation(name: "Simulator devices", path: "Library/Developer/CoreSimulator/Devices", what: "Apps and data inside your simulators. Erasing resets them like a new phone.", command: "xcrun simctl delete unavailable", safety: .review),
    ]

    public func scan(_ context: ScanContext) async -> ScanOutput {
        var output = ScanOutput()
        let present = Self.locations.filter { DiskUsage.exists(context.home + "/" + $0.path) }
        let sizes = await DiskUsage.bytes(of: present.map { context.home + "/" + $0.path })
        for location in present {
            let path = context.home + "/" + location.path
            let bytes = sizes[path] ?? 0
            guard bytes >= minimumBytes else { continue }
            output.findings.append(Finding(
                category: category,
                title: location.name,
                detail: location.what,
                paths: [path],
                bytes: bytes,
                safety: location.safety,
                command: location.command,
                modified: DiskUsage.modified(path),
                cleanupCommand: location.cleanup
            ))
        }
        return output
    }
}
