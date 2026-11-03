import Foundation
import Testing
@testable import SiftCore

@Suite struct ParsingTests {
    @Test func duOutput() {
        #expect(DiskUsage.parseDu("4096\t/Users/me/node_modules\n") == 4096 * 1024)
        #expect(DiskUsage.parseDu("") == 0)
        #expect(DiskUsage.parseDu("du: cannot read") == 0)
    }

    @Test func brewVersions() {
        let parsed = ToolchainScanner.parseBrewVersions("gh 2.80.0\nopenssl@3 3.4.1 3.5.3 3.6.1\nsqlite 3.53.0\n")
        #expect(parsed.count == 3)
        #expect(parsed[1].0 == "openssl@3")
        #expect(parsed[1].1 == ["3.4.1", "3.5.3", "3.6.1"])
    }

    @Test func pathCheckReportsOnlyMissingFolders() {
        let lines = ["/usr/local/bin", "/usr/bin", "/usr/local/bin", "/Users/nobody/.rvm/bin", "/Users/nobody/.rvm/bin",
                     "some text a startup file printed", "/var/run/com.apple.security.cryptexd/codex.system/bootstrap/usr/bin"]
        #expect(ToolchainScanner.missingPathFolders(lines) == ["/Users/nobody/.rvm/bin"])
    }
}

@Suite struct ShellTests {
    @Test func runsByAbsolutePath() async throws {
        let result = try await Shell.run("/bin/echo", ["hello"])
        #expect(result.status == 0)
        #expect(result.stdout == "hello\n")
    }

    @Test func refusesNonExecutables() async {
        await #expect(throws: ShellError.self) { try await Shell.run("log", ["show"]) }
    }

    @Test func timesOut() async {
        await #expect(throws: ShellError.self) { try await Shell.run("/bin/sleep", ["5"], timeout: 0.5) }
    }

    @Test func quotesPaths() {
        #expect(Shell.quote("/a b/it's") == "'/a b/it'\\''s'")
    }
}

@Suite struct ProjectClutterTests {
    /// A throwaway projects folder with a pnpm app, a monorepo package and a lookalike `build` folder.
    func makeProjects() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sift-tests-\(UUID().uuidString)")
        func write(_ path: String, _ contents: String = "x") throws {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try contents.write(to: url, atomically: true, encoding: .utf8)
        }
        try write("web/package.json", "{}")
        try write("web/pnpm-lock.yaml")
        try write("web/node_modules/react/index.js", String(repeating: "a", count: 2_000_000))
        try write("web/node_modules/react/node_modules/inner/index.js")
        try write("mono/yarn.lock")
        try write("mono/apps/site/package.json", "{}")
        try write("mono/apps/site/node_modules/x.js", String(repeating: "b", count: 2_000_000))
        try write("notes/build/readme.txt", String(repeating: "c", count: 2_000_000))
        return root
    }

    @Test func findsDependenciesOncePerProject() throws {
        let root = try makeProjects()
        defer { try? FileManager.default.removeItem(at: root) }
        // The temp folder sits behind the /var → /private/var link and the walk reports real paths,
        // so compare what comes after the folder's unique name.
        let marker = root.lastPathComponent + "/"
        let hits = ProjectClutterScanner.find(in: root.path, maxDepth: 8).map { hit in
            hit.path.range(of: marker).map { String(hit.path[$0.upperBound...]) } ?? hit.path
        }.sorted()
        #expect(hits == ["mono/apps/site/node_modules", "web/node_modules"])
    }

    @Test func rebuildCommandComesFromTheLockfile() throws {
        let root = try makeProjects()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(ProjectClutterScanner.installCommand(near: root.path + "/web", roots: [root.path]) == "pnpm install")
        #expect(ProjectClutterScanner.installCommand(near: root.path + "/mono/apps/site", roots: [root.path]) == "yarn install")
    }

    @Test func monorepoPackagesAreNamedByRepo() throws {
        let root = try makeProjects()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("mono/.git"), withIntermediateDirectories: true)
        #expect(ProjectClutterScanner.projectLabel(root.path + "/mono/apps/site", roots: [root.path]) == "mono/apps/site")
        #expect(ProjectClutterScanner.projectLabel(root.path + "/web", roots: [root.path]) == "web")
    }

    @Test func scanReportsSizesAndHints() async throws {
        let root = try makeProjects()
        defer { try? FileManager.default.removeItem(at: root) }
        let output = await ProjectClutterScanner().scan(ScanContext(home: root.path, projectRoots: [root.path]))
        let web = try #require(output.findings.first { $0.title == "node_modules in web" })
        #expect(web.bytes >= 2_000_000)
        #expect(web.detail.contains("pnpm install"))
        #expect(web.safety == .rebuildable)
    }
}

@Suite struct ReportTests {
    let report = ScanReport(
        startedAt: Date(timeIntervalSince1970: 0), finishedAt: Date(timeIntervalSince1970: 60),
        totalBytes: 250_000_000_000, availableBytes: 100_000_000_000,
        findings: [
            Finding(category: .packageCaches, title: "npm cache", detail: "Downloaded <npm> packages.", paths: ["/x/.npm"], bytes: 800_000_000, safety: .rebuildable, command: "npm cache clean --force"),
            Finding(category: .downloads, title: "Win10.iso", detail: "Disk image.", paths: ["/x/Win10.iso"], bytes: 5_700_000_000, safety: .review),
        ],
        notes: []
    )

    @Test func totalsBySafetyAndCategory() {
        #expect(report.bytes(safety: .rebuildable) == 800_000_000)
        #expect(report.bytes(in: .downloads) == 5_700_000_000)
        #expect(report.usedBytes == 150_000_000_000)
    }

    @Test func snapshotsRoundTrip() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sift-snap-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SnapshotStore(folder: folder)
        try store.save(report)
        let loaded = try #require(store.latest())
        #expect(loaded.findings.count == 2)
        #expect(loaded.availableBytes == report.availableBytes)
    }
}
