import Foundation

public enum DiskUsage {
    /// Allocated size of a file or folder in bytes. Uses `du -x` so it stays on one volume and
    /// doesn't count mounted disk images, such as iOS simulator runtimes, as if they were folders.
    public static func bytes(of path: String) async -> Int64 {
        // du exits non-zero when it can't read some subfolders, but still prints the total it could read.
        guard let result = try? await Shell.run("/usr/bin/du", ["-xsk", path], timeout: 600) else { return 0 }
        return parseDu(result.stdout)
    }

    /// Sizes many paths, a few at a time.
    public static func bytes(of paths: [String], concurrency: Int = 6) async -> [String: Int64] {
        var results: [String: Int64] = [:]
        await withTaskGroup(of: (String, Int64).self) { group in
            var pending = paths.makeIterator()
            for _ in 0..<concurrency {
                guard let path = pending.next() else { break }
                group.addTask { (path, await bytes(of: path)) }
            }
            while let (path, size) = await group.next() {
                results[path] = size
                if let next = pending.next() {
                    group.addTask { (next, await bytes(of: next)) }
                }
            }
        }
        return results
    }

    /// Total and free bytes on the volume holding `path`, matching Finder.
    /// `available` includes purgeable space (local snapshots and caches macOS removes by itself
    /// when it needs room), as Finder's "available" does; `purgeable` is that part on its own.
    public static func volume(for path: String) -> (total: Int64, available: Int64, purgeable: Int64) {
        let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [
            .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
        ])
        let freeNow = Int64(values?.volumeAvailableCapacity ?? 0)
        let available = max(values?.volumeAvailableCapacityForImportantUsage ?? freeNow, freeNow)
        return (Int64(values?.volumeTotalCapacity ?? 0), available, available - freeNow)
    }

    static func parseDu(_ output: String) -> Int64 {
        guard let first = output.split(whereSeparator: \.isWhitespace).first, let kilobytes = Int64(first) else { return 0 }
        return kilobytes * 1024
    }

    static func modified(_ path: String) -> Date? {
        try? URL(fileURLWithPath: path).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    static func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }
}
