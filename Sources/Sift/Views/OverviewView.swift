import AppKit
import SiftCore
import SwiftUI

struct OverviewView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let report = model.report {
            ScrollView {
                VStack(spacing: 0) {
                    ResultsBand(report: report)
                    VStack(alignment: .leading, spacing: 20) {
                        if !model.hasFullDiskAccess {
                            FullDiskAccessBanner()
                        }
                        // A threat matters more than disk space, so it goes first.
                        if !model.openThreats.isEmpty { SecuritySummaryCard() }
                        CategoryTiles(report: report)
                        if model.openThreats.isEmpty { SecuritySummaryCard() }
                        DiskCard(report: report)
                        BiggestItemsCard()
                        if !report.notes.isEmpty {
                            NotesSection(notes: report.notes)
                        }
                        if let error = model.lastError {
                            Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.review)
                        }
                    }
                    .padding(28)
                    .frame(maxWidth: 980)
                    .frame(maxWidth: .infinity)
                }
            }
            .background(Theme.canvas)
            .navigationTitle("Overview")
        } else {
            HomeScreen()
                .navigationTitle("Sift")
        }
    }
}

// MARK: - Results band

/// The headline after a scan: how much was found, how much is safe, one button, and the rings.
private struct ResultsBand: View {
    @Environment(AppModel.self) private var model
    let report: ScanReport

    var body: some View {
        let found = report.findings.reduce(Int64(0)) { $0 + $1.bytes }
        ZStack {
            BrandBackground()
            HStack(alignment: .center, spacing: 40) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Scanned \(report.finishedAt.formatted(.relative(presentation: .named))) · took \(Int(report.finishedAt.timeIntervalSince(report.startedAt))) s")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.white.opacity(0.7))
                    VStack(alignment: .leading, spacing: 2) {
                        AnimatedBytes(bytes: found)
                            .font(.system(size: 64, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text("found on your Mac")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    HStack(spacing: 18) {
                        BandStat(bytes: report.bytes(safety: .rebuildable), label: "safe to clear", symbol: "arrow.triangle.2.circlepath")
                        BandStat(bytes: report.bytes(safety: .review), label: "worth a look", symbol: "eye")
                    }
                    HStack(spacing: 14) {
                        if model.selectedBytes > 0 {
                            Button {
                                model.reviewCleanup()
                            } label: {
                                Label("Review & Clean \(ByteFormat.string(model.selectedBytes))", systemImage: "sparkles")
                            }
                            .buttonStyle(OnBrandButtonStyle(large: true))
                        }
                        if let freed = model.freedSinceLastScan, freed != 0 {
                            Label("\(freed > 0 ? "+" : "−")\(ByteFormat.string(abs(freed))) free since last scan",
                                  systemImage: freed > 0 ? "arrow.up" : "arrow.down")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(.white.opacity(0.8))
                        }
                    }
                    .padding(.top, 4)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)

                Sunburst(
                    report: report,
                    onSelectCategory: { model.navigate(to: .category($0)) },
                    onSelectFinding: { model.open($0) }
                )
                .padding(18)
                .background(.white.opacity(0.08), in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.14)))
                .frame(width: 320, height: 320)
                // The band is dark in both themes, so the rings and their labels use dark-mode colors.
                .environment(\.colorScheme, .dark)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 32)
            .frame(maxWidth: 980)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct BandStat: View {
    let bytes: Int64
    let label: String
    let symbol: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.callout.weight(.bold))
                .frame(width: 28, height: 28)
                .background(.white.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(ByteFormat.string(bytes)).font(.headline).monospacedDigit()
                Text(label).font(.caption).foregroundStyle(.white.opacity(0.7))
            }
        }
    }
}

// MARK: - Tiles

/// One tile per category: its color, size and count, and the way in.
private struct CategoryTiles: View {
    @Environment(AppModel.self) private var model
    let report: ScanReport

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 12)], spacing: 12) {
            ForEach(FindingCategory.allCases) { category in
                CategoryTile(category: category, bytes: report.bytes(in: category), count: report.findings(in: category).count) {
                    model.navigate(to: .category(category))
                }
            }
        }
    }
}

private struct CategoryTile: View {
    let category: FindingCategory
    let bytes: Int64
    let count: Int
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                IconBadge(symbol: category.symbol, color: Theme.color(for: category), size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    // Tiny leftovers still count; "All clear" only when nothing was found at all.
                    Text(count == 0 ? "All clear" : bytes < 1_000_000 ? "Under 1 MB" : ByteFormat.string(bytes))
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(count > 0 ? Theme.text : Theme.safe)
                    Text(category.title)
                        .font(.callout.weight(.medium))
                        .lineLimit(2, reservesSpace: true)
                    Text(count == 0 ? "Nothing found" : "\(count) \(count == 1 ? "item" : "items")")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.surface)
                    .shadow(color: .black.opacity(hovering ? 0.12 : 0.05), radius: hovering ? 16 : 10, y: hovering ? 6 : 3)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(hovering ? Theme.color(for: category).opacity(0.6) : Theme.separator)
            )
            .offset(y: hovering ? -2 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.18), value: hovering)
    }
}

// MARK: - Disk

private struct DiskCard: View {
    let report: ScanReport

    var body: some View {
        let total = max(Double(report.totalBytes), 1)
        let safe = Double(report.bytes(safety: .rebuildable))
        let review = Double(report.bytes(safety: .review))
        let other = max(Double(report.usedBytes) - safe - review, 0)
        Card(padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Macintosh HD", systemImage: "internaldrive").font(.headline)
                    Spacer()
                    AnimatedBytes(bytes: report.availableBytes).font(.headline)
                    Text("free of \(ByteFormat.string(report.totalBytes))").foregroundStyle(Theme.secondaryText)
                }
                if let purgeable = report.purgeableBytes, purgeable > 0 {
                    Text("Matches Finder. Includes \(ByteFormat.string(purgeable)) that macOS frees by itself when it needs room (local Time Machine snapshots and system caches).")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                GeometryReader { geo in
                    HStack(spacing: 2) {
                        ForEach(Array([(safe, Theme.safe), (review, Theme.review), (other, Theme.otherUsed)].enumerated()), id: \.offset) { _, part in
                            Rectangle().fill(part.1).frame(width: max(0, geo.size.width * part.0 / total - 2))
                        }
                        Rectangle().fill(Theme.free)
                    }
                }
                .frame(height: 12)
                .clipShape(Capsule())
                HStack(spacing: 18) {
                    Key(color: Theme.safe, label: "Safe to clear", value: report.bytes(safety: .rebuildable))
                    Key(color: Theme.review, label: "Worth a look", value: report.bytes(safety: .review))
                    Key(color: Theme.otherUsed, label: "Everything else", value: nil)
                    Key(color: Theme.free, label: "Free", value: nil)
                }
            }
        }
    }
}

private struct Key: View {
    let color: Color
    let label: String
    let value: Int64?

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.separator))
                .frame(width: 10, height: 10)
            Text(label)
            if let value { Text(ByteFormat.string(value)).fontWeight(.semibold).monospacedDigit() }
        }
        .font(.caption)
        .foregroundStyle(Theme.secondaryText)
    }
}

// MARK: - Biggest items

private struct SectionHeader: View {
    let title: String
    var trailing: String?

    var body: some View {
        HStack {
            Text(title).font(.title3.weight(.semibold))
            Spacer()
            if let trailing { Text(trailing).font(.caption).foregroundStyle(Theme.secondaryText) }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }
}

private struct BiggestItemsCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let items = model.biggestFindings(limit: 6)
        if !items.isEmpty {
            Card(padding: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(title: "Biggest items", trailing: "across all categories")
                    ForEach(items) { finding in
                        HStack(spacing: 12) {
                            SelectionCheck(isOn: model.isSelected(finding)) { model.toggleSelection(finding) }
                            Button {
                                model.open(finding)
                            } label: {
                                HStack(spacing: 12) {
                                    IconBadge(symbol: finding.category.symbol, color: Theme.color(for: finding.category), size: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(finding.title).font(.body.weight(.medium)).lineLimit(1)
                                        Text(abbreviate(finding.paths.first ?? ""))
                                            .font(.caption)
                                            .foregroundStyle(Theme.secondaryText)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer(minLength: 12)
                                    SafetyBadge(safety: finding.safety)
                                    Text(ByteFormat.string(finding.bytes))
                                        .font(.body.weight(.semibold))
                                        .monospacedDigit()
                                        .frame(width: 84, alignment: .trailing)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .hoverHighlight()
                    }
                }
            }
        }
    }
}

// MARK: - Notes and access

private struct NotesSection: View {
    let notes: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(notes, id: \.self) { note in
                Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.horizontal, 4)
    }
}

struct FullDiskAccessBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            IconBadge(symbol: "lock.shield", color: Theme.review, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("Give Sift Full Disk Access for complete results").font(.headline)
                Text("macOS hides parts of Library until you allow it. Sift only reads these folders.")
                    .font(.callout)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            Button("Open Settings") { model.openFullDiskAccessSettings() }
        }
        .padding(14)
        .background(Theme.review.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.review.opacity(0.25)))
    }
}
