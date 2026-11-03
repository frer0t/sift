import Foundation

public struct ScanContext: Sendable {
    public var home: String
    /// Folders searched for projects.
    public var projectRoots: [String]

    public init(home: String = NSHomeDirectory(), projectRoots: [String]? = nil) {
        self.home = home
        self.projectRoots = projectRoots ?? [home + "/Documents", home + "/Developer", home + "/Projects", home + "/code"]
            .filter { FileManager.default.fileExists(atPath: $0) }
    }
}

public struct ScanOutput: Sendable {
    public var findings: [Finding] = []
    public var notes: [String] = []
    public init() {}
}

public protocol Scanner: Sendable {
    var category: FindingCategory { get }
    func scan(_ context: ScanContext) async -> ScanOutput
}

public struct ScanEngine: Sendable {
    public var scanners: [any Scanner]

    public init(scanners: [any Scanner]? = nil) {
        self.scanners = scanners ?? [
            ProjectClutterScanner(),
            PackageCacheScanner(),
            AppLeftoverScanner(),
            ToolchainScanner(),
            DownloadsScanner(),
        ]
    }

    /// Runs every scanner at the same time. `progress` is called as each one finishes, with the
    /// space that scanner found, so a running total can be shown while the rest are still working.
    public func run(
        _ context: ScanContext = ScanContext(),
        progress: @escaping @Sendable (FindingCategory, Int64) async -> Void = { _, _ in }
    ) async -> ScanReport {
        let started = Date()
        var findings: [Finding] = []
        var notes: [String] = []
        await withTaskGroup(of: (FindingCategory, ScanOutput).self) { group in
            for scanner in scanners {
                group.addTask { (scanner.category, await scanner.scan(context)) }
            }
            for await (category, output) in group {
                findings += output.findings
                notes += output.notes
                await progress(category, output.findings.reduce(0) { $0 + $1.bytes })
            }
        }
        let volume = DiskUsage.volume(for: context.home)
        return ScanReport(
            startedAt: started,
            finishedAt: Date(),
            totalBytes: volume.total,
            availableBytes: volume.available,
            purgeableBytes: volume.purgeable,
            findings: findings,
            notes: notes
        )
    }
}

public enum FullDiskAccess {
    /// macOS only lets apps with Full Disk Access open the privacy database, so reading it is a reliable check.
    public static var isGranted: Bool {
        FileHandle(forReadingAtPath: NSHomeDirectory() + "/Library/Application Support/com.apple.TCC/TCC.db") != nil
    }

    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
}
