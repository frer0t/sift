import Foundation

public enum ReportExporter {
    public static func json(_ report: ScanReport) throws -> Data {
        try encoder.encode(report)
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// Keeps one JSON file per scan so the app can show what changed since last time.
public struct SnapshotStore: Sendable {
    public let folder: URL

    public init(folder: URL? = nil) {
        self.folder = folder ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Sift/Snapshots", isDirectory: true)
    }

    public func save(_ report: ScanReport) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = Self.fileFormatter.string(from: report.finishedAt) + ".json"
        try ReportExporter.json(report).write(to: folder.appendingPathComponent(name), options: .atomic)
    }

    public func latest() -> ScanReport? {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        guard let newest = files.filter({ $0.pathExtension == "json" }).max(by: { $0.lastPathComponent < $1.lastPathComponent }),
              let data = try? Data(contentsOf: newest) else { return nil }
        return try? ReportExporter.decoder.decode(ScanReport.self, from: data)
    }

    static var fileFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HHmmss"
        return formatter
    }
}

/// Keeps the latest security audit so the overview can show it before the next scan.
public struct SecurityStore: Sendable {
    public let file: URL

    public init(file: URL? = nil) {
        self.file = file ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Sift/security.json")
    }

    public func save(_ report: SecurityReport) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ReportExporter.encoder.encode(report).write(to: file, options: .atomic)
    }

    public func latest() -> SecurityReport? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? ReportExporter.decoder.decode(SecurityReport.self, from: data)
    }
}
