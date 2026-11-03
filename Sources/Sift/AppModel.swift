import AppKit
import Observation
import SwiftUI
import SiftCore

/// A screen in Sift. Overview is home; categories are one level down.
enum Screen: Hashable {
    case overview
    case category(FindingCategory)
    case security
}

@MainActor @Observable
final class AppModel {
    private(set) var report: ScanReport?
    /// The scan before `report`, for "since last scan" figures.
    private(set) var previous: ScanReport?
    private(set) var isScanning = false
    private(set) var finishedCategories: Set<FindingCategory> = []
    private(set) var scanStartedAt: Date?
    /// Space found so far by the scanners that have finished, for the live total while scanning.
    private(set) var scanFoundBytes: Int64 = 0
    private(set) var hasFullDiskAccess = FullDiskAccess.isGranted
    private(set) var lastError: String?
    private(set) var screen = Screen.overview
    private(set) var backStack: [Screen] = []
    private(set) var forwardStack: [Screen] = []
    /// The item most recently opened in the category list, shown as the last breadcrumb.
    var currentFinding: Finding?
    /// First-launch welcome sheet; reopened from Help → Welcome to Sift.
    var showOnboarding = !UserDefaults.standard.bool(forKey: AppModel.onboardedKey)
    var onboardingStep = 0
    private static let onboardedKey = "didFinishOnboarding"

    func finishOnboarding(startScan: Bool) {
        UserDefaults.standard.set(true, forKey: Self.onboardedKey)
        showOnboarding = false
        if startScan { Task { await scan() } }
    }

    func showWelcome() {
        onboardingStep = 0
        showOnboarding = true
    }

    /// A finding to open and scroll to when its category appears, e.g. from "Biggest items".
    var focusedFinding: Finding.ID?

    private let store = SnapshotStore()

    // MARK: Security

    /// The latest audit of launch agents, SSH keys, profiles and cron. Runs alongside every scan.
    private(set) var security: SecurityReport?
    private(set) var isAuditing = false
    /// What happened to each finding Sift was asked to fix, by finding ID.
    private(set) var fixResults: [String: RemediationResult] = [:]
    private(set) var fixing: String?
    private let securityStore = SecurityStore()
    private let remediator = SecurityRemediator()

    func audit() async {
        guard !isAuditing else { return }
        isAuditing = true
        defer { isAuditing = false }
        let result = await SecurityScanner().scan()
        security = result
        fixResults = fixResults.filter { id, _ in result.findings.contains { $0.id == id } }
        try? securityStore.save(result)
    }

    func fix(_ finding: SecurityFinding) async {
        fixing = finding.id
        defer { fixing = nil }
        fixResults[finding.id] = await remediator.fix(finding)
    }

    /// Findings not yet dealt with.
    var openSecurityFindings: [SecurityFinding] {
        (security?.findings ?? []).filter { finding in
            switch fixResults[finding.id] {
            case .removed?, .script?: false
            default: true
            }
        }
    }

    var openThreats: [SecurityFinding] { openSecurityFindings.filter { $0.severity == .danger } }

    /// Development only: shows the security page with a sample threat, touching nothing.
    func debugShowSampleThreat() {
        security = SecurityReport(date: Date(), findings: DebugSamples.securityFindings, checks: [
            .init(title: "Login items and launch agents", detail: "14 checked for hidden scripts, downloads and unsigned programs"),
            .init(title: "SSH keys", detail: "1 can sign in; Remote Login is off"),
            .init(title: "Configuration profiles", detail: "None installed"),
            .init(title: "Scheduled tasks (cron)", detail: "None"),
        ], logsReachBack: Date().addingTimeInterval(-30 * 24 * 3600))
    }

    // MARK: Cleanup state

    enum CleanupPhase: Equatable {
        case review
        case cleaning(done: Int, total: Int)
        case finished
    }

    /// Findings ticked for cleanup.
    private(set) var selected: Set<Finding.ID> = []
    var showCleanup = false
    private(set) var cleanupPhase = CleanupPhase.review
    /// The latest cleanup, for Undo and Free Up Space Now.
    private(set) var lastCleanup: CleanupRecord?
    /// Free space before the latest cleanup was finished, for the "now X free" payoff.
    private(set) var freeBeforeCleanup: Int64?
    private let cleaner = Cleaner()

    init() {
        report = store.latest()
        security = securityStore.latest()
        selectSafeDefaults()
    }

    func scan() async {
        guard !isScanning else { return }
        isScanning = true
        finishedCategories = []
        scanFoundBytes = 0
        scanStartedAt = Date()
        // Old results would be misleading while new ones come in; keep them only for "since last scan".
        if report != nil { previous = report }
        report = nil
        selected.removeAll()
        navigate(to: .overview)
        hasFullDiskAccess = FullDiskAccess.isGranted
        defer { isScanning = false }

        // The audit is quick and independent of disk usage, so it runs at the same time.
        let auditing = Task { await audit() }
        let result = await ScanEngine().run { [weak self] category, bytes in
            await MainActor.run {
                guard let self else { return }
                self.finishedCategories.insert(category)
                withAnimation(.smooth) { self.scanFoundBytes += bytes }
            }
        }
        await auditing.value
        report = result
        selectSafeDefaults()
        do {
            try store.save(result)
        } catch {
            lastError = "Couldn't save this scan for comparison next time: \(error.localizedDescription)"
        }
    }

    func refreshAccess() {
        hasFullDiskAccess = FullDiskAccess.isGranted
    }

    /// Development only: lets the screenshot tour show the not-scanned and no-match states.
    func debugForgetReport() { report = nil }
    var debugSearchQuery: String?

    // MARK: Selection and cleanup

    var selectedFindings: [Finding] {
        (report?.findings ?? []).filter { selected.contains($0.id) }.sorted { $0.bytes > $1.bytes }
    }

    var selectedBytes: Int64 { selectedFindings.reduce(0) { $0 + $1.bytes } }

    func isSelected(_ finding: Finding) -> Bool { selected.contains(finding.id) }

    func toggleSelection(_ finding: Finding) {
        if selected.contains(finding.id) { selected.remove(finding.id) } else { selected.insert(finding.id) }
    }

    func setSelected(_ findings: [Finding], _ isSelected: Bool) {
        let ids = Set(findings.map(\.id))
        if isSelected { selected.formUnion(ids) } else { selected.subtract(ids) }
    }

    func clearSelection() { selected.removeAll() }

    /// Projects changed more recently than this keep their dependencies ticked off by default.
    static let activeProjectWindow: TimeInterval = 14 * 24 * 60 * 60

    /// Ticks what can be rebuilt with one command and won't get in the way: package caches, and
    /// dependencies of projects nobody has touched for two weeks. Active projects, anything marked
    /// "review first" and anything in Downloads wait for the person to choose.
    func selectSafeDefaults() {
        let cutoff = Date().addingTimeInterval(-Self.activeProjectWindow)
        selected = Set((report?.findings ?? []).filter { finding in
            guard finding.safety == .rebuildable, finding.bytes > 0 else { return false }
            switch finding.category {
            case .packageCaches: return true
            case .projectClutter: return (finding.modified ?? .distantPast) < cutoff
            default: return false
            }
        }.map(\.id))
    }

    func reviewCleanup() {
        cleanupPhase = .review
        showCleanup = true
    }

    func performCleanup() async {
        let items = selectedFindings
        guard !items.isEmpty else { return }
        cleanupPhase = .cleaning(done: 0, total: items.count)
        let record = await cleaner.clean(items) { [weak self] done in
            await MainActor.run { self?.cleanupPhase = .cleaning(done: done, total: items.count) }
        }
        lastCleanup = record
        freeBeforeCleanup = nil
        let moved = Set(record.entries.map(\.original))
        if let report {
            let remaining = report.findings.filter { !$0.paths.allSatisfy(moved.contains) }
            self.report = report.updated(findings: remaining, availableBytes: DiskUsage.volume(for: NSHomeDirectory()).available, purgeableBytes: DiskUsage.volume(for: NSHomeDirectory()).purgeable)
        }
        selected.subtract(items.filter { $0.paths.allSatisfy(moved.contains) }.map(\.id))
        cleanupPhase = .finished
    }

    /// Puts the last cleanup's items back, then rescans so they show up again.
    func undoLastCleanup() {
        guard let record = lastCleanup else { return }
        lastCleanup = cleaner.undo(record)
        showCleanup = false
        Task { await scan() }
    }

    /// Removes only the last cleanup's items from the Trash, so the space is actually free.
    func freeSpaceFromLastCleanup() {
        guard let record = lastCleanup else { return }
        freeBeforeCleanup = report?.availableBytes
        lastCleanup = cleaner.freeSpace(record)
        if let report {
            self.report = report.updated(findings: report.findings, availableBytes: DiskUsage.volume(for: NSHomeDirectory()).available, purgeableBytes: DiskUsage.volume(for: NSHomeDirectory()).purgeable)
        }
    }

    /// Development only: shows the cleanup result screens with made-up numbers, moving nothing.
    func debugShowCleanupResult(_ state: CleanupRecord.State) {
        let entries = selectedFindings.prefix(12).map {
            CleanupRecord.Entry(title: $0.title, category: $0.category, original: $0.paths.first ?? "", trashed: $0.cleanupCommand == nil ? "/sample" : "",
                                bytes: $0.bytes, command: $0.cleanupCommand?.display)
        }
        let jdk = CleanupRecord.Entry(title: "Java 8 (Oracle)", category: .toolchain, original: "/Library/Java/JavaVirtualMachines/jdk1.8.0_111.jdk",
                                      trashed: "", bytes: 380_000_000)
        lastCleanup = CleanupRecord(id: UUID(), date: Date(), entries: Array(entries), failures: [
            .init(title: "Leftover container", path: "~/Library/Containers/com.example.app", reason: "macOS protects this folder. Move it to the Trash in Finder instead."),
        ], state: state, adminScript: NSHomeDirectory() + "/Library/Application Support/Sift/Scripts/admin-cleanup-sample.sh", adminItems: [jdk])
        freeBeforeCleanup = state == .freed ? (report?.availableBytes ?? 0) - lastCleanup!.bytes : nil
        cleanupPhase = .finished
        showCleanup = true
    }

    /// The largest findings across every category.
    func biggestFindings(limit: Int) -> [Finding] {
        Array((report?.findings ?? []).sorted { $0.bytes > $1.bytes }.prefix(limit))
    }

    /// Change in free space since the previous scan, if there was one.
    var freedSinceLastScan: Int64? {
        guard let report, let previous else { return nil }
        // Scans saved before Sift counted purgeable space measured free space differently.
        guard (report.purgeableBytes == nil) == (previous.purgeableBytes == nil) else { return nil }
        return report.availableBytes - previous.availableBytes
    }

    func reveal(_ paths: [String]) {
        let urls = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(FullDiskAccess.settingsURL)
    }

    func navigate(to destination: Screen) {
        guard destination != screen else { return }
        backStack.append(screen)
        forwardStack.removeAll()
        show(destination)
    }

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }

    func goBack() {
        guard let destination = backStack.popLast() else { return }
        forwardStack.append(screen)
        show(destination)
    }

    func goForward() {
        guard let destination = forwardStack.popLast() else { return }
        backStack.append(screen)
        show(destination)
    }

    private func show(_ destination: Screen) {
        currentFinding = nil
        // Pages switch instantly; animated transitions between them felt slow.
        screen = destination
    }

    func open(_ finding: Finding) {
        focusedFinding = finding.id
        navigate(to: .category(finding.category))
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
