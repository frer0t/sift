import Foundation
import SiftCore

// Runs a scan from the terminal and prints what the app would show.
// Usage: swift run sift-scan [--json] [--security]

if CommandLine.arguments.contains("--security") {
    let security = await SecurityScanner().scan()
    if CommandLine.arguments.contains("--json") {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        FileHandle.standardOutput.write(try encoder.encode(security))
        exit(0)
    }
    for check in security.checks { print("\(check.title): \(check.detail)") }
    print("Logs reach back to: \(security.logsReachBack.map { "\($0)" } ?? "unknown")")
    for finding in security.findings {
        print("\n[\(finding.severity.label)] \(finding.title)\n  \(finding.summary)")
        finding.reasons.forEach { print("  - \($0)") }
        if !finding.contacts.isEmpty { print("  contacts: \(finding.contacts.joined(separator: ", "))") }
        if let decoded = finding.decoded { print("  decoded:\n" + decoded.split(separator: "\n").map { "    " + $0 }.joined(separator: "\n")) }
    }
    if security.findings.isEmpty { print("\nNothing suspicious found.") }
    exit(0)
}

let engine = ScanEngine()
let report = await engine.run { category, bytes in
    FileHandle.standardError.write(Data("  done: \(category.title) (\(ByteFormat.string(bytes)))\n".utf8))
}

if CommandLine.arguments.contains("--json") {
    FileHandle.standardOutput.write(try ReportExporter.json(report))
    exit(0)
}

func pad(_ s: String, _ width: Int) -> String {
    s.count >= width ? String(s.prefix(width - 1)) + "…" : s + String(repeating: " ", count: width - s.count)
}

print("")
print("Free \(ByteFormat.string(report.availableBytes)) of \(ByteFormat.string(report.totalBytes))   ·   safe to clear \(ByteFormat.string(report.bytes(safety: .rebuildable)))   ·   worth a look \(ByteFormat.string(report.bytes(safety: .review)))   ·   \(Int(report.finishedAt.timeIntervalSince(report.startedAt)))s")
for category in FindingCategory.allCases {
    let findings = report.findings(in: category)
    print("\n\(category.title.uppercased())  \(ByteFormat.string(report.bytes(in: category)))  (\(findings.count))")
    for finding in findings {
        let size = finding.bytes > 0 ? ByteFormat.string(finding.bytes) : "—"
        print("  \(pad(size, 10)) \(pad(finding.safety.label, 14)) \(pad(finding.title, 52)) \(finding.paths.count > 1 ? "[\(finding.paths.count) places]" : "")")
    }
}
if !report.notes.isEmpty {
    print("\nNOTES")
    report.notes.forEach { print("  - \($0)") }
}
