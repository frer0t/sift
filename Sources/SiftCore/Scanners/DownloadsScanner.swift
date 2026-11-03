import Foundation

public struct DownloadsScanner: Scanner {
    public let category = FindingCategory.downloads
    public var largeBytes: Int64 = 100_000_000
    public var installerBytes: Int64 = 20_000_000

    public init() {}

    static let installers: Set<String> = ["dmg", "iso", "pkg", "zip", "xip", "img"]
    static let videos: Set<String> = ["mp4", "mov", "m4v", "insv", "insp", "mkv", "avi", "lrv"]

    public func scan(_ context: ScanContext) async -> ScanOutput {
        var output = ScanOutput()
        let root = context.home + "/Downloads"
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: root) else { return output }
        let paths = entries.filter { !$0.hasPrefix(".") }.map { root + "/" + $0 }
        let sizes = await DiskUsage.bytes(of: paths)

        for path in paths {
            let bytes = sizes[path] ?? 0
            let ext = (path as NSString).pathExtension.lowercased()
            let isInstaller = Self.installers.contains(ext)
            guard bytes >= largeBytes || (isInstaller && bytes >= installerBytes) else { continue }
            output.findings.append(Finding(
                category: category,
                title: (path as NSString).lastPathComponent,
                detail: Self.describe(ext: ext, isFolder: Self.isFolder(path)),
                paths: [path],
                bytes: bytes,
                safety: .review,
                modified: DiskUsage.modified(path)
            ))
        }
        return output
    }

    static func describe(ext: String, isFolder: Bool) -> String {
        if isFolder { return "A large folder in Downloads. Move what you need somewhere permanent." }
        switch ext {
        case "iso", "dmg", "img": return "Disk image. Usually safe to delete once the app or system is installed."
        case "pkg", "xip": return "Installer. Usually safe to delete once installed."
        case "zip": return "Archive. Check whether you already unpacked it."
        case _ where videos.contains(ext): return "Video. Move it to Photos, a phone or a drive before deleting it here."
        default: return "Large file in Downloads."
        }
    }

    static func isFolder(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
