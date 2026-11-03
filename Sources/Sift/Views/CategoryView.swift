import SiftCore
import SwiftUI

struct CategoryView: View {
    @Environment(AppModel.self) private var model
    let category: FindingCategory

    @State private var filter: Safety?
    @State private var sort = SortOrder.size
    @State private var query = ""
    /// One item open at a time, like an accordion.
    @State private var expanded: Finding.ID?
    /// An item picked in the treemap (or from "Biggest items") moves to the top of the list;
    /// one opened by clicking its row stays where it is.
    @State private var pinned: Finding.ID?

    enum SortOrder: String, CaseIterable, Identifiable {
        case size = "Largest first"
        case name = "Name"
        case recent = "Recently changed"
        var id: String { rawValue }
    }

    private var allFindings: [Finding] { model.report?.findings(in: category) ?? [] }

    private var shown: [Finding] {
        let matching = allFindings.filter { finding in
            (filter == nil || finding.safety == filter)
                && (query.isEmpty || finding.title.localizedCaseInsensitiveContains(query)
                    || finding.paths.contains { $0.localizedCaseInsensitiveContains(query) })
        }
        var sorted: [Finding]
        switch sort {
        case .size: sorted = matching.sorted { $0.bytes > $1.bytes }
        case .name: sorted = matching.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .recent: sorted = matching.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        }
        // An item picked from the treemap moves to the top; closing it returns it to its sorted place.
        if let pinned, let index = sorted.firstIndex(where: { $0.id == pinned }) {
            sorted.insert(sorted.remove(at: index), at: 0)
        }
        return sorted
    }

    var body: some View {
        let findings = shown
        let largest = max(allFindings.map(\.bytes).max() ?? 1, 1)
        ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Header(category: category, findings: allFindings, scanned: model.report != nil)

                    if model.report == nil {
                        NotScannedCard(category: category)
                    } else if allFindings.isEmpty {
                        AllClearCard(category: category, scannedAt: model.report?.finishedAt)
                    } else {
                        if allFindings.filter({ $0.bytes > 0 }).count >= 2 {
                            Card(padding: 12) {
                                TreemapView(findings: allFindings, highlighted: expanded.map { [$0] } ?? []) { finding in
                                    // Clicking the open item's box again closes it, like clicking its row.
                                    if expanded == finding.id { toggle(finding.id) } else { open(finding) }
                                }
                            }
                        }

                        Controls(filter: $filter, sort: $sort, query: $query, findings: allFindings)

                        if findings.isEmpty {
                            NoMatchesCard(query: query, filter: filter) {
                                filter = nil
                                query = ""
                            }
                        } else {
                            Card(padding: 6) {
                                LazyVStack(spacing: 2) {
                                    ForEach(findings) { finding in
                                        FindingRow(
                                            finding: finding,
                                            share: Double(finding.bytes) / Double(largest),
                                            isExpanded: expanded == finding.id
                                        ) {
                                            toggle(finding.id)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(28)
                .frame(maxWidth: 980)
                .frame(maxWidth: .infinity)
            }
        .background(Theme.canvas)
        .onAppear {
            openFocused()
            if let debugQuery = model.debugSearchQuery { query = debugQuery }
        }
        .onChange(of: model.focusedFinding) { openFocused() }
        .navigationTitle(category.title)
        .onChange(of: category) {
            filter = nil
            query = ""
            expanded = nil
            pinned = nil
        }
    }

    /// A click on a row: opens or closes it in place.
    private func toggle(_ id: Finding.ID) {
        if expanded == id {
            withAnimation(.snappy(duration: 0.25)) {
                expanded = nil
                pinned = nil
            }
            model.currentFinding = nil
        } else {
            model.currentFinding = allFindings.first { $0.id == id }
            withAnimation(.snappy(duration: 0.25)) {
                expanded = id
                pinned = nil
            }
        }
    }

    /// Opens an item picked in the treemap or elsewhere and moves it to the top of the list,
    /// clearing filters so it's there.
    private func open(_ finding: Finding) {
        filter = nil
        query = ""
        model.currentFinding = finding
        withAnimation(.snappy(duration: 0.25)) {
            expanded = finding.id
            pinned = finding.id
        }
    }

    /// Opens the finding chosen elsewhere (e.g. "Biggest items") once this category is on screen.
    private func openFocused() {
        guard let id = model.focusedFinding, let finding = allFindings.first(where: { $0.id == id }) else { return }
        model.focusedFinding = nil
        open(finding)
    }
}

// MARK: - Header and controls

private struct Header: View {
    let category: FindingCategory
    let findings: [Finding]
    let scanned: Bool

    var body: some View {
        let total = findings.reduce(Int64(0)) { $0 + $1.bytes }
        HStack(alignment: .center, spacing: 16) {
            IconBadge(symbol: category.symbol, color: Theme.color(for: category), size: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(category.title).font(.system(size: 26, weight: .bold))
                Text(category.blurb).foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 16)
            if !findings.isEmpty {
                VStack(alignment: .trailing, spacing: 2) {
                    AnimatedBytes(bytes: total).font(.system(size: 28, weight: .bold, design: .rounded))
                    Text("\(findings.count) \(findings.count == 1 ? "item" : "items")")
                        .font(.callout)
                        .foregroundStyle(Theme.secondaryText)
                }
            } else if scanned {
                Pill(text: "All clear", symbol: "checkmark", color: Theme.safe)
            }
        }
    }
}

private struct Controls: View {
    @Binding var filter: Safety?
    @Binding var sort: CategoryView.SortOrder
    @Binding var query: String
    let findings: [Finding]

    @Environment(AppModel.self) private var model

    var body: some View {
        let allSelected = !findings.isEmpty && findings.allSatisfy(model.isSelected)
        HStack(spacing: 8) {
            Button(allSelected ? "Deselect All" : "Select All") { model.setSelected(findings, !allSelected) }
                .buttonStyle(.plain)
                .font(.callout.weight(.medium))
                .foregroundStyle(Theme.accent)
                .padding(.trailing, 6)
            Chip(title: "All", count: findings.count, color: Theme.accent, selected: filter == nil) { filter = nil }
            ForEach([Safety.rebuildable, .review], id: \.self) { safety in
                let count = findings.filter { $0.safety == safety }.count
                if count > 0 {
                    Chip(title: safety.label, count: count, color: Theme.color(for: safety), selected: filter == safety) {
                        filter = filter == safety ? nil : safety
                    }
                }
            }
            Spacer()
            SearchField(text: $query)
            Picker("Sort", selection: $sort) {
                ForEach(CategoryView.SortOrder.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.menu)
            .fixedSize()
        }
        .animation(.snappy(duration: 0.2), value: filter)
    }
}

/// A rounded search field that sits with the filters, next to what it filters.
private struct SearchField: View {
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondaryText)
            TextField("Search", text: $text)
                .textFieldStyle(.plain)
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.secondaryText)
                    .help("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(width: 220)
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(focused ? Theme.accent : Theme.separator, lineWidth: focused ? 1.5 : 1))
        .animation(.snappy(duration: 0.15), value: focused)
    }
}

/// A filter toggle with a count, filled when selected.
private struct Chip: View {
    let title: String
    let count: Int
    let color: Color
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                Text("\(count)")
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(selected ? Theme.onAccent.opacity(0.25) : color.opacity(0.14), in: Capsule())
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(selected ? Theme.onAccent : color)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(selected ? color : color.opacity(hovering ? 0.12 : 0.07), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Empty states

/// One shape for every empty state: a centered card with a symbol, a title, a line of explanation
/// and whatever helps next.
private struct EmptyStateCard<Symbol: View, Extra: View>: View {
    let title: String
    let message: String
    @ViewBuilder let symbol: Symbol
    @ViewBuilder let extra: Extra

    var body: some View {
        Card(padding: 32) {
            VStack(spacing: 18) {
                symbol
                VStack(spacing: 6) {
                    Text(title).font(.title2.weight(.bold))
                    Text(message)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                extra
            }
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }
}

/// Scanned and found nothing: good news, with what was checked so it can be trusted.
private struct AllClearCard: View {
    let category: FindingCategory
    let scannedAt: Date?

    var body: some View {
        EmptyStateCard(
            title: category.allClearTitle,
            message: "Sift checked this Mac \(scannedAt.map { $0.formatted(.relative(presentation: .named)) } ?? "recently") and found nothing to clear here."
        ) {
            Image(systemName: "checkmark")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Theme.safe)
                .frame(width: 72, height: 72)
                .background(Theme.safe.opacity(0.13), in: Circle())
        } extra: {
            VStack(alignment: .leading, spacing: 10) {
                Text("What Sift checked")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                ForEach(category.checks, id: \.self) { check in
                    Label {
                        Text(check)
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.safe)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }
}

private struct NotScannedCard: View {
    @Environment(AppModel.self) private var model
    let category: FindingCategory

    var body: some View {
        EmptyStateCard(
            title: "Not scanned yet",
            message: "Scan this Mac to see \(category.title.lowercased()). It takes about a minute and only reads."
        ) {
            IconBadge(symbol: category.symbol, color: Theme.color(for: category), size: 72)
        } extra: {
            Button {
                Task { await model.scan() }
            } label: {
                Label("Scan This Mac", systemImage: "sparkle.magnifyingglass")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(model.isScanning)
        }
    }
}

private struct NoMatchesCard: View {
    let query: String
    let filter: Safety?
    let clear: () -> Void

    var body: some View {
        EmptyStateCard(title: "No matching items", message: message) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 72, height: 72)
                .background(Theme.secondaryText.opacity(0.1), in: Circle())
        } extra: {
            Button("Clear Search and Filters", action: clear)
                .controlSize(.large)
        }
    }

    private var message: String {
        switch (query.isEmpty, filter) {
        case (false, let filter?): "Nothing marked “\(filter.label)” matches “\(query)”."
        case (false, nil): "Nothing here matches “\(query)”."
        case (true, let filter?): "Nothing here is marked “\(filter.label)”."
        case (true, nil): "Nothing to show."
        }
    }
}

// MARK: - Treemap

/// Every item in the category as a box sized by the space it uses. Click a box to open that item.
private struct TreemapView: View {
    let findings: [Finding]
    /// Items open in the list below, drawn emphasized so you can see where they sit.
    let highlighted: Set<Finding.ID>
    let onSelect: (Finding) -> Void
    @State private var hovered: Finding.ID?

    var body: some View {
        GeometryReader { geo in
            let rects = Treemap.layout(findings.map { Double($0.bytes) }, in: CGRect(origin: .zero, size: geo.size))
            let rankBySize = Dictionary(uniqueKeysWithValues: findings.sorted { $0.bytes > $1.bytes }.enumerated().map { ($1.id, $0) })
            ZStack(alignment: .topLeading) {
                ForEach(Array(findings.enumerated()), id: \.element.id) { index, finding in
                    let rect = rects[index].insetBy(dx: 1.5, dy: 1.5)
                    if rect.width > 2, rect.height > 2 {
                        cell(finding, size: rect.size, rank: rankBySize[finding.id] ?? 0)
                            .frame(width: rect.width, height: rect.height)
                            .offset(x: rect.minX, y: rect.minY)
                    }
                }
            }
        }
        .frame(height: 230)
    }

    private func cell(_ finding: Finding, size: CGSize, rank: Int) -> some View {
        let color = Theme.color(for: finding.category)
        let isHovered = hovered == finding.id || highlighted.contains(finding.id)
        // Bigger items are stronger; "review first" items get a dashed outline so status still shows.
        let strength = max(0.14, 0.42 - Double(rank) * 0.03)
        return RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(color.opacity(isHovered ? strength + 0.2 : strength))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(color.opacity(isHovered ? 1 : 0.55),
                                  style: StrokeStyle(lineWidth: isHovered ? 1.5 : 1, dash: finding.safety == .review ? [4, 3] : []))
            )
            .overlay(alignment: .topLeading) {
                if size.width > 64, size.height > 34 {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(finding.title).font(.caption.weight(.semibold)).lineLimit(size.height > 60 && size.width > 120 ? 2 : 1)
                        Text(ByteFormat.string(finding.bytes)).font(.caption2).monospacedDigit().foregroundStyle(Theme.secondaryText)
                    }
                    .padding(7)
                }
            }
            .contentShape(Rectangle())
            .onHover { hovered = $0 ? finding.id : (hovered == finding.id ? nil : hovered) }
            .onTapGesture { onSelect(finding) }
            .animation(.snappy(duration: 0.15), value: isHovered)
            .help("\(finding.title) · \(ByteFormat.string(finding.bytes))")
            .accessibilityElement()
            .accessibilityLabel("\(finding.title), \(ByteFormat.string(finding.bytes)), \(finding.safety.label)")
            .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Rows

private struct FindingRow: View {
    @Environment(AppModel.self) private var model
    let finding: Finding
    /// Size relative to the largest item in the category, drawn as a small bar beside the size.
    let share: Double
    let isExpanded: Bool
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                SelectionCheck(isOn: model.isSelected(finding)) { model.toggleSelection(finding) }
                    .padding(.leading, 12)
                    .help("Select for cleanup")
            Button(action: toggle) {
                HStack(spacing: 12) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.secondaryText)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(finding.title).font(.body.weight(.medium)).lineLimit(1)
                        Text(abbreviate(finding.paths.first ?? ""))
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 12)
                    if let modified = finding.modified {
                        Text(modified.formatted(.relative(presentation: .named)))
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    SafetyBadge(safety: finding.safety)
                    VStack(alignment: .trailing, spacing: 5) {
                        Text(finding.bytes > 0 ? ByteFormat.string(finding.bytes) : "—")
                            .font(.body.weight(.semibold))
                            .monospacedDigit()
                        GrowingBar(fraction: share, color: Theme.color(for: finding.category), height: 4)
                    }
                    .frame(width: 92)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            }

            if isExpanded {
                FindingDetail(finding: finding)
                    .padding(.leading, 36)
                    .padding([.trailing, .bottom], 14)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        // Only the row under the pointer and the open row stand out; the open one also gets an outline.
        .background(Theme.accent.opacity(isExpanded ? 0.06 : (hovering ? 0.035 : 0)), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.accent.opacity(isExpanded ? 0.4 : 0)))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.15), value: hovering)
    }
}

private struct FindingDetail: View {
    @Environment(AppModel.self) private var model
    let finding: Finding
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Details use Markdown backticks for commands, e.g. `pnpm install`.
            Text((try? AttributedString(markdown: finding.detail)) ?? AttributedString(finding.detail))
                .foregroundStyle(Theme.text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)

            if let command = finding.command {
                HStack(spacing: 10) {
                    Image(systemName: "terminal").foregroundStyle(Theme.secondaryText)
                    Text(command)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    Button {
                        model.copy(command)
                        withAnimation(.snappy) { copied = true }
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.6))
                            withAnimation(.snappy) { copied = false }
                        }
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .padding(10)
                .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(finding.paths.count == 1 ? "Location" : "\(finding.paths.count) locations")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                ForEach(finding.paths, id: \.self) { path in
                    HStack(spacing: 8) {
                        Text(abbreviate(path))
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 8)
                        Button("Reveal") { model.reveal([path]) }
                            .controlSize(.small)
                    }
                }
            }
        }
    }
}

// MARK: - Shared

struct SafetyBadge: View {
    let safety: Safety

    var body: some View {
        Pill(text: safety.label, symbol: symbol, color: Theme.color(for: safety))
    }

    private var symbol: String {
        switch safety {
        case .rebuildable: "arrow.triangle.2.circlepath"
        case .review: "eye"
        case .keep: "lock"
        }
    }
}

/// Shows paths under the home folder as `~/…`, the way developers write them.
func abbreviate(_ path: String) -> String {
    (path as NSString).abbreviatingWithTildeInPath
}
