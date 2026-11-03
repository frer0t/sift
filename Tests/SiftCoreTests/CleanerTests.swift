import Foundation
import Testing
@testable import SiftCore

/// Moves items into a scratch "Trash" folder so tests never touch the real Trash.
struct ScratchTrasher: Trasher {
    let trash: URL

    func trash(_ url: URL) throws -> URL {
        let target = trash.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)
        try FileManager.default.moveItem(at: url, to: target)
        return target
    }

    func restore(_ trashed: URL, to original: URL) throws {
        try SystemTrasher().restore(trashed, to: original)
    }

    func deletePermanently(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }
}

@Suite struct CleanerTests {
    /// A fake home folder with a project, a cache and a few things that must never move.
    struct Sandbox {
        let home: URL
        let trash: URL
        let logs: URL

        init() throws {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("sift-clean-\(UUID().uuidString)")
            home = root.appendingPathComponent("home")
            trash = root.appendingPathComponent("trash")
            logs = root.appendingPathComponent("logs")
            for folder in [trash, logs] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
            for file in ["Documents/app/node_modules/react/index.js", "Documents/app/.git/objects/pack", "Documents/app/.env",
                         "Library/Caches/pnpm/meta.json", "Downloads/Win10.iso"] {
                let url = home.appendingPathComponent(file)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try "x".write(to: url, atomically: true, encoding: .utf8)
            }
        }

        var cleaner: Cleaner {
            Cleaner(trasher: ScratchTrasher(trash: trash), logFolder: logs, scriptFolder: logs, locateTool: { _ in nil })
        }
        func path(_ relative: String) -> String { home.appendingPathComponent(relative).path }
        func exists(_ relative: String) -> Bool { FileManager.default.fileExists(atPath: path(relative)) }

        func finding(_ relative: String, bytes: Int64 = 1_000) -> Finding {
            Finding(category: .projectClutter, title: relative, detail: "", paths: [path(relative)], bytes: bytes, safety: .rebuildable)
        }
    }

    @Test func movesItemsToTheTrashAndRecordsThem() async throws {
        let box = try Sandbox()
        let record = await box.cleaner.clean([box.finding("Documents/app/node_modules", bytes: 5_000)], home: box.home.path)
        #expect(!box.exists("Documents/app/node_modules"))
        #expect(record.entries.count == 1)
        #expect(record.bytes == 5_000)
        #expect(record.failures.isEmpty)
        #expect(record.state == .inTrash)
        #expect(FileManager.default.fileExists(atPath: record.entries[0].trashed))
    }

    @Test func undoPutsEverythingBack() async throws {
        let box = try Sandbox()
        let record = await box.cleaner.clean([box.finding("Documents/app/node_modules"), box.finding("Library/Caches/pnpm")], home: box.home.path)
        let undone = box.cleaner.undo(record)
        #expect(undone.state == .undone)
        #expect(undone.failures.isEmpty)
        #expect(box.exists("Documents/app/node_modules/react/index.js"))
        #expect(box.exists("Library/Caches/pnpm/meta.json"))
    }

    @Test func freeSpaceRemovesOnlyThisCleanupsItems() async throws {
        let box = try Sandbox()
        let unrelated = box.trash.appendingPathComponent("someone-elses-file.txt")
        try "keep me".write(to: unrelated, atomically: true, encoding: .utf8)
        let record = await box.cleaner.clean([box.finding("Documents/app/node_modules")], home: box.home.path)
        let freed = box.cleaner.freeSpace(record)
        #expect(freed.state == .freed)
        #expect(!FileManager.default.fileExists(atPath: record.entries[0].trashed))
        #expect(FileManager.default.fileExists(atPath: unrelated.path))
    }

    @Test func refusesWhatMustNeverMove() async throws {
        let box = try Sandbox()
        let dangerous = ["Documents", "Downloads", "Library/Caches", "Documents/app/.git/objects", "Documents/app/.env", "Documents/gone"]
        let record = await box.cleaner.clean(dangerous.map { box.finding($0) }, home: box.home.path)
        #expect(record.entries.isEmpty)
        #expect(record.failures.count == dangerous.count)
        #expect(box.exists("Documents/app/.env"))
        #expect(box.exists("Documents/app/.git/objects/pack"))
    }

    @Test func refusesAnythingOutsideHome() {
        #expect(Cleaner.refusal(for: "/Applications/Xcode.app", home: "/Users/me") != nil)
        #expect(Cleaner.refusal(for: "/Users/me/../other/file", home: "/Users/me") != nil)
        #expect(Cleaner.refusal(for: "/Users/meme/file", home: "/Users/me") != nil)
    }

    @Test func savesARecordForLater() async throws {
        let box = try Sandbox()
        _ = await box.cleaner.clean([box.finding("Downloads/Win10.iso")], home: box.home.path)
        let logs = try FileManager.default.contentsOfDirectory(atPath: box.logs.path)
        #expect(logs.count == 1)
    }

    /// Records tool runs instead of executing anything, and empties the cache like the tool would.
    actor FakeTool {
        var runs: [(String, [String])] = []
        func record(_ executable: String, _ arguments: [String]) { runs.append((executable, arguments)) }
    }

    @Test func cachesWithAToolAreCleanedByThatTool() async throws {
        let box = try Sandbox()
        let fake = FakeTool()
        let cachePath = box.path("Library/Caches/pnpm")
        let cleaner = Cleaner(
            trasher: ScratchTrasher(trash: box.trash), logFolder: box.logs, scriptFolder: box.logs,
            runCommand: { executable, arguments, _ in
                await fake.record(executable, arguments)
                try? FileManager.default.removeItem(atPath: cachePath + "/meta.json")
                return CommandResult(status: 0, stdout: "", stderr: "")
            },
            locateTool: { $0 == "pnpm" ? "/fake/bin/pnpm" : nil }
        )
        let finding = Finding(category: .packageCaches, title: "pnpm store", detail: "", paths: [cachePath], bytes: 4096,
                              safety: .rebuildable, cleanupCommand: .init(tool: "pnpm", arguments: ["store", "prune"]))
        let record = await cleaner.clean([finding], home: box.home.path)

        let runs = await fake.runs
        #expect(runs.count == 1)
        #expect(runs.first?.0 == "/fake/bin/pnpm")
        #expect(runs.first?.1 == ["store", "prune"])
        #expect(record.entries.first?.command == "pnpm store prune")
        #expect(record.entries.first?.wasTrashed == false)
        #expect(box.exists("Library/Caches/pnpm"), "the tool cleans inside its cache; the folder itself stays")
    }

    @Test func missingToolFallsBackToTheTrash() async throws {
        let box = try Sandbox()
        let finding = Finding(category: .packageCaches, title: "pnpm cache", detail: "", paths: [box.path("Library/Caches/pnpm")], bytes: 10,
                              safety: .rebuildable, cleanupCommand: .init(tool: "pnpm", arguments: ["store", "prune"]))
        let record = await box.cleaner.clean([finding], home: box.home.path)
        #expect(record.entries.first?.wasTrashed == true)
        #expect(!box.exists("Library/Caches/pnpm"))
    }

    @Test func failedToolCommandIsReportedNotHidden() async throws {
        let box = try Sandbox()
        let cleaner = Cleaner(
            trasher: ScratchTrasher(trash: box.trash), logFolder: box.logs, scriptFolder: box.logs,
            runCommand: { _, _, _ in CommandResult(status: 1, stdout: "", stderr: "ERR_PNPM_STORE_LOCKED store is in use") },
            locateTool: { _ in "/fake/bin/pnpm" }
        )
        let finding = Finding(category: .packageCaches, title: "pnpm store", detail: "", paths: [box.path("Library/Caches/pnpm")], bytes: 10,
                              safety: .rebuildable, cleanupCommand: .init(tool: "pnpm", arguments: ["store", "prune"]))
        let record = await cleaner.clean([finding], home: box.home.path)
        #expect(record.entries.isEmpty)
        #expect(record.failures.first?.reason.contains("ERR_PNPM_STORE_LOCKED") == true)
    }

    @Test func undoSkipsWhatAToolCleaned() async throws {
        let box = try Sandbox()
        var record = CleanupRecord(id: UUID(), date: Date(), entries: [
            .init(title: "npm cache", category: .packageCaches, original: "/x", trashed: "", bytes: 1, command: "npm cache clean --force"),
        ], failures: [], state: .inTrash)
        record = box.cleaner.undo(record)
        #expect(record.failures.isEmpty, "tool cleanups have nothing in the Trash to put back")
    }

    @Test func systemItemsGoIntoAReadableAdminScript() async throws {
        let box = try Sandbox()
        let jdk = Finding(category: .toolchain, title: "Java 8", detail: "", paths: ["/Library/Java/JavaVirtualMachines/jdk1.8.0_111.jdk"],
                          bytes: 300, safety: .review)
        let record = await box.cleaner.clean([jdk], home: box.home.path)
        let scriptPath = try #require(record.adminScript)
        let script = try String(contentsOfFile: scriptPath, encoding: .utf8)
        #expect(script.contains("rm -rf -- '/Library/Java/JavaVirtualMachines/jdk1.8.0_111.jdk'"))
        #expect(script.contains("sudo"))
        #expect(record.adminItems.count == 1)
        #expect(record.entries.isEmpty)
    }

    @Test func homebrewVersionsAreAllowedButNotTheCellarItself() {
        #expect(Cleaner.refusal(for: "/usr/local/Cellar/openssl@3", home: "/Users/me") != nil)
        #expect(Cleaner.refusal(for: "/usr/local/Cellar", home: "/Users/me") != nil)
        #expect(Cleaner.refusal(for: "/usr/local/Cellar/openssl@3/3.4.1/lib", home: "/Users/me") != nil)
    }
}
