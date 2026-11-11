import Foundation

/// Where a finding's space comes from, named the way a developer thinks about it.
public enum FindingCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case projectClutter
    case packageCaches
    case appLeftovers
    case toolchain
    case downloads

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .projectClutter: "Project dependencies & builds"
        case .packageCaches: "Package & build caches"
        case .appLeftovers: "Leftovers from removed apps"
        case .toolchain: "Duplicate tools & versions"
        case .downloads: "Large downloads"
        }
    }

    public var blurb: String {
        switch self {
        case .projectClutter: "Installed packages and build output inside your projects. Rebuilt by an install or build."
        case .packageCaches: "Shared caches kept by package managers and Xcode. They refill on their own."
        case .appLeftovers: "Settings and data left in Library and your home folder by apps that are no longer installed."
        case .toolchain: "Old versions, duplicate runtimes and PATH entries that point nowhere."
        case .downloads: "Disk images, installers and videos sitting in Downloads."
        }
    }

    /// Headline when a scan found nothing here. Good news, so it says so.
    public var allClearTitle: String {
        switch self {
        case .projectClutter: "No project clutter"
        case .packageCaches: "Caches are tidy"
        case .appLeftovers: "No leftovers from removed apps"
        case .toolchain: "No duplicate tools"
        case .downloads: "Downloads is tidy"
        }
    }

    /// What the scanner looked at, shown when it found nothing so "nothing" can be trusted.
    public var checks: [String] {
        switch self {
        case .projectClutter: [
            "node_modules, .next, dist, build and other rebuildable folders",
            "Projects in ~/Documents, ~/Developer, ~/Projects and ~/code",
            "Only folders over 1 MB are listed",
        ]
        case .packageCaches: [
            "pnpm, npm, Yarn, Bun, pip, uv, Cargo and Go caches",
            "Gradle, Maven, CocoaPods and Homebrew downloads",
            "Xcode DerivedData, simulators and device support",
        ]
        case .appLeftovers: [
            "Application Support, Containers, Caches and Preferences",
            "Dot-folders in your home folder from editors and AI tools",
            "Every folder matched against the apps installed on this Mac",
            "macOS's own folders are never counted",
        ]
        case .toolchain: [
            "One version of each Homebrew package",
            "At most one Java and one Ruby version manager",
            "Node versions installed with nvm",
            "Every folder in your PATH exists",
        ]
        case .downloads: [
            "Disk images and installers over 20 MB",
            "Any file or folder over 100 MB",
        ]
        }
    }

    public var symbol: String {
        switch self {
        case .projectClutter: "shippingbox"
        case .packageCaches: "archivebox"
        case .appLeftovers: "app.dashed"
        case .toolchain: "wrench.and.screwdriver"
        case .downloads: "arrow.down.circle"
        }
    }
}

/// How safe a finding is to remove.
public enum Safety: String, Codable, Sendable, CaseIterable, Comparable {
    /// Regenerated automatically or by one command.
    case rebuildable
    /// Probably not needed, but a person should look first.
    case review
    /// Shown for context only.
    case keep

    public var label: String {
        switch self {
        case .rebuildable: "Rebuildable"
        case .review: "Review first"
        case .keep: "Keep"
        }
    }

    private var rank: Int {
        switch self {
        case .rebuildable: 0
        case .review: 1
        case .keep: 2
        }
    }

    public static func < (lhs: Safety, rhs: Safety) -> Bool { lhs.rank < rhs.rank }
}

/// A tool's own clean-up command, used instead of the Trash where the tool knows better
/// what's still in use (e.g. `pnpm store prune` keeps packages projects still link to).
public struct CleanupCommand: Codable, Sendable, Hashable {
    public let tool: String
    public let arguments: [String]

    public init(tool: String, arguments: [String]) {
        self.tool = tool
        self.arguments = arguments
    }

    public var display: String { ([tool] + arguments).joined(separator: " ") }
}

/// One thing using space (or causing clutter), with what it is and how to deal with it.
public struct Finding: Identifiable, Codable, Sendable, Hashable {
    public var id: String { category.rawValue + ":" + (paths.first ?? title) }
    public let category: FindingCategory
    public let title: String
    public let detail: String
    public let paths: [String]
    public let bytes: Int64
    public let safety: Safety
    /// A command the user can run to clean this up themselves.
    public let command: String?
    public let modified: Date?
    /// Cleaned with this tool command instead of the Trash, when the tool is installed.
    public let cleanupCommand: CleanupCommand?

    public init(
        category: FindingCategory,
        title: String,
        detail: String,
        paths: [String],
        bytes: Int64,
        safety: Safety,
        command: String? = nil,
        modified: Date? = nil,
        cleanupCommand: CleanupCommand? = nil
    ) {
        self.category = category
        self.title = title
        self.detail = detail
        self.paths = paths
        self.bytes = bytes
        self.safety = safety
        self.command = command
        self.modified = modified
        self.cleanupCommand = cleanupCommand
    }
}

/// The result of one full scan.
public struct ScanReport: Codable, Sendable {
    public let startedAt: Date
    public let finishedAt: Date
    public let totalBytes: Int64
    /// Free space as Finder shows it, purgeable space included.
    public let availableBytes: Int64
    /// The part of `availableBytes` macOS frees by itself when needed (snapshots, caches).
    /// Missing from scans saved before Sift reported it.
    public let purgeableBytes: Int64?
    public let findings: [Finding]
    public let notes: [String]

    public init(startedAt: Date, finishedAt: Date, totalBytes: Int64, availableBytes: Int64, purgeableBytes: Int64? = nil, findings: [Finding], notes: [String]) {
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.totalBytes = totalBytes
        self.availableBytes = availableBytes
        self.purgeableBytes = purgeableBytes
        self.findings = findings
        self.notes = notes
    }

    public var usedBytes: Int64 { totalBytes - availableBytes }

    /// The same scan with some findings removed and fresh free space, e.g. after a cleanup.
    public func updated(findings: [Finding], availableBytes: Int64, purgeableBytes: Int64? = nil) -> ScanReport {
        ScanReport(startedAt: startedAt, finishedAt: finishedAt, totalBytes: totalBytes,
                   availableBytes: availableBytes, purgeableBytes: purgeableBytes ?? self.purgeableBytes, findings: findings, notes: notes)
    }

    public func findings(in category: FindingCategory) -> [Finding] {
        findings.filter { $0.category == category }.sorted { $0.bytes > $1.bytes }
    }

    public func bytes(in category: FindingCategory) -> Int64 {
        findings.lazy.filter { $0.category == category }.reduce(0) { $0 + $1.bytes }
    }

    public func bytes(safety: Safety) -> Int64 {
        findings.lazy.filter { $0.safety == safety }.reduce(0) { $0 + $1.bytes }
    }
}

public enum ByteFormat {
    /// Sizes the way Finder shows them (decimal GB).
    public static func string(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
