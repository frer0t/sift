import SiftCore
import SwiftUI

/// Everything Sift found as two rings: categories inside, each category's biggest items outside.
/// Hovering a slice names it in the middle; clicking opens it.
struct Sunburst: View {
    let report: ScanReport
    let onSelectCategory: (FindingCategory) -> Void
    let onSelectFinding: (Finding) -> Void

    @State private var hovered: String?
    @State private var progress = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Items shown individually per category; the rest share one "smaller items" slice.
    private static let itemsPerCategory = 10
    /// Gap between neighbouring slices, as a fraction of the circle.
    private static let gap = 0.0035

    struct Slice: Identifiable {
        let id: String
        let start: Double
        let end: Double
        let isOuter: Bool
        let category: FindingCategory
        let title: String
        let bytes: Int64
        let finding: Finding?
        /// 0 for the largest item in its category, rising for smaller ones; shades the outer ring.
        let rank: Int
    }

    private var total: Int64 { report.findings.reduce(0) { $0 + $1.bytes } }

    /// Smallest share of the circle a category or an item gets, so even a few kilobytes stay
    /// visible and can be hovered. Sizes in labels are always the real ones.
    private static let minCategoryShare = 0.035
    private static let minItemShare = 0.006

    private var slices: [Slice] {
        let present = FindingCategory.allCases.compactMap { category -> (FindingCategory, [Finding], Int64)? in
            let findings = report.findings(in: category).filter { $0.bytes > 0 }
            let bytes = findings.reduce(Int64(0)) { $0 + $1.bytes }
            return bytes > 0 ? (category, findings, bytes) : nil
        }
        let total = Double(max(present.reduce(0) { $0 + $1.2 }, 1))
        let widened = present.map { max(Double($0.2) / total, Self.minCategoryShare) }
        let widenedSum = widened.reduce(0, +)

        var slices: [Slice] = []
        var start = 0.0
        for ((category, findings, bytes), share) in zip(present, widened) {
            let range = share / widenedSum
            let end = start + range
            slices.append(Slice(id: "c:" + category.rawValue, start: start, end: end, isOuter: false, category: category,
                                title: category.title, bytes: bytes, finding: nil, rank: 0))

            // As many items as fit at their minimum size; the rest share one slice.
            let fit = max(1, min(Self.itemsPerCategory, Int(range / Self.minItemShare)))
            var shown = Array(findings.prefix(fit))
            var rest = Array(findings.dropFirst(fit))
            if !rest.isEmpty, shown.count > 1 {
                rest.insert(shown.removeLast(), at: 0)
            }
            var pieces: [(Finding?, Int64, String)] = shown.map { ($0, $0.bytes, $0.title) }
            if !rest.isEmpty {
                pieces.append((nil, rest.reduce(0) { $0 + $1.bytes }, "\(rest.count) smaller items"))
            }
            let piecesTotal = Double(max(pieces.reduce(0) { $0 + $1.1 }, 1))
            let pieceShares = pieces.map { max(Double($0.1) / piecesTotal * range, Self.minItemShare) }
            let pieceSum = pieceShares.reduce(0, +)

            var itemStart = start
            for (rank, (piece, share)) in zip(pieces, pieceShares).enumerated() {
                let itemEnd = itemStart + share / pieceSum * range
                let id = piece.0.map { "f:" + $0.id } ?? "r:" + category.rawValue
                slices.append(Slice(id: id, start: itemStart, end: itemEnd, isOuter: true, category: category,
                                    title: piece.2, bytes: piece.1, finding: piece.0, rank: piece.0 == nil ? Self.itemsPerCategory : rank))
                itemStart = itemEnd
            }
            start = end
        }
        return slices
    }

    var body: some View {
        let slices = slices
        let hoveredSlice = slices.first { $0.id == hovered }
        GeometryReader { geo in
            let radius = min(geo.size.width, geo.size.height) / 2
            ZStack {
                ForEach(slices) { slice in
                    let shape = Arc(
                        start: slice.start * progress,
                        end: max(slice.start * progress, slice.end * progress - Self.gap),
                        inner: radius * (slice.isOuter ? 0.70 : 0.40),
                        outer: radius * (slice.isOuter ? 1.0 : 0.67)
                    )
                    shape
                        .fill(fill(for: slice))
                        .opacity(hovered == nil || hovered == slice.id || isParent(slice, of: hoveredSlice) ? 1 : 0.35)
                        .contentShape(shape)
                        .onHover { inside in
                            if inside { hovered = slice.id } else if hovered == slice.id { hovered = nil }
                        }
                        .onTapGesture {
                            if let finding = slice.finding { onSelectFinding(finding) } else { onSelectCategory(slice.category) }
                        }
                        .help("\(slice.title) · \(ByteFormat.string(slice.bytes))")
                }
                CenterLabel(slice: hoveredSlice, total: total, count: report.findings.count)
                    .frame(width: radius * 0.72)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.snappy(duration: 0.15), value: hovered)
        }
        .aspectRatio(1, contentMode: .fit)
        .onAppear {
            withAnimation(reduceMotion ? nil : .smooth(duration: 1.0)) { progress = 1 }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary(slices))
    }

    private func fill(for slice: Slice) -> Color {
        let color = Theme.color(for: slice.category)
        guard slice.isOuter else { return color }
        // Outer slices fade from strong to light as items get smaller, so the biggest stand out.
        return color.opacity(max(0.38, 0.85 - Double(slice.rank) * 0.05))
    }

    /// When an item is hovered, its category stays lit too, so you can see where it belongs.
    private func isParent(_ slice: Slice, of hovered: Slice?) -> Bool {
        guard let hovered, hovered.isOuter, !slice.isOuter else { return false }
        return hovered.category == slice.category
    }

    private func accessibilitySummary(_ slices: [Slice]) -> String {
        let parts = slices.filter { !$0.isOuter }.map { "\($0.title) \(ByteFormat.string($0.bytes))" }
        return "Sift found \(ByteFormat.string(total)): " + parts.joined(separator: ", ")
    }
}

/// What's in the middle of the rings: the total, or the hovered slice.
private struct CenterLabel: View {
    let slice: Sunburst.Slice?
    let total: Int64
    let count: Int

    var body: some View {
        VStack(spacing: 3) {
            if let slice {
                Text(slice.isOuter ? slice.category.title : "Category")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.color(for: slice.category))
                    .lineLimit(1)
                Text(ByteFormat.string(slice.bytes))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(slice.title)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            } else {
                AnimatedBytes(bytes: total)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("found in \(count) items")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .allowsHitTesting(false)
    }
}

/// A ring segment between two radii, from `start` to `end` as fractions of a full turn from 12 o'clock.
private struct Arc: Shape {
    var start: Double
    var end: Double
    var inner: Double
    var outer: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(start, end) }
        set { start = newValue.first; end = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let from = Angle.degrees(start * 360 - 90)
        let to = Angle.degrees(end * 360 - 90)
        var path = Path()
        guard end > start else { return path }
        path.addArc(center: center, radius: outer, startAngle: from, endAngle: to, clockwise: false)
        path.addArc(center: center, radius: inner, startAngle: to, endAngle: from, clockwise: true)
        path.closeSubpath()
        return path
    }
}
