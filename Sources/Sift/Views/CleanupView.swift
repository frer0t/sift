import SiftCore
import SwiftUI

/// Review what's ticked, move it to the Trash, then see what was gained, with Undo always offered.
struct CleanupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            switch model.cleanupPhase {
            case .review: ReviewStep()
            case .cleaning(let done, let total): CleaningStep(done: done, total: total)
            case .finished: ResultStep()
            }
        }
        .frame(width: 640, height: 600)
        .background(Theme.canvas)
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
    }
}

// MARK: - Review

private struct ReviewStep: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let items = model.selectedFindings
        let plan = CleanupPlan(items)
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                IconBadge(symbol: "trash", color: Theme.accent, size: 52)
                Text(plan.onlyTrash
                     ? "Move \(items.count) \(items.count == 1 ? "item" : "items") to the Trash"
                     : "Clean \(items.count) \(items.count == 1 ? "item" : "items")")
                    .font(.system(size: 24, weight: .bold))
                HStack(spacing: 6) {
                    AnimatedBytes(bytes: model.selectedBytes).font(.title3.weight(.semibold)).foregroundStyle(Theme.accent)
                    Text("· " + plan.summary).foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(.top, 28)
            .padding(.bottom, 18)

            ScrollView {
                VStack(spacing: 14) {
                    ForEach(FindingCategory.allCases) { category in
                        let group = items.filter { $0.category == category }
                        if !group.isEmpty {
                            Card(padding: 8) {
                                VStack(alignment: .leading, spacing: 0) {
                                    HStack(spacing: 8) {
                                        RoundedRectangle(cornerRadius: 3).fill(Theme.color(for: category)).frame(width: 10, height: 10)
                                        Text(category.title).font(.headline)
                                        Spacer()
                                        Text(ByteFormat.string(group.reduce(0) { $0 + $1.bytes }))
                                            .font(.callout.weight(.semibold))
                                            .monospacedDigit()
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    ForEach(group) { finding in
                                        HStack(spacing: 10) {
                                            SelectionCheck(isOn: model.isSelected(finding)) { model.toggleSelection(finding) }
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(finding.title).lineLimit(1)
                                                Text(abbreviate(finding.paths.first ?? ""))
                                                    .font(.caption)
                                                    .foregroundStyle(Theme.secondaryText)
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)
                                                CleanupMethodLabel(finding: finding)
                                            }
                                            Spacer(minLength: 8)
                                            if finding.safety == .review { SafetyBadge(safety: .review) }
                                            Text(ByteFormat.string(finding.bytes)).monospacedDigit().foregroundStyle(Theme.secondaryText)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 12)
            }

            Label {
                Text("Most items go to the Trash, where Undo puts them back. Caches with their own clean-up command use it instead; those free space right away and can't be undone, but the tool downloads what it needs again. Projects you changed in the last two weeks aren't ticked unless you tick them.")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "arrow.uturn.backward.circle.fill").foregroundStyle(Theme.safe)
            }
            .font(.callout)
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 28)
            .padding(.vertical, 12)

            SheetFooter {
                Button("Cancel") { model.showCleanup = false }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.large)
                Button {
                    Task { await model.performCleanup() }
                } label: {
                    Label(plan.onlyTrash ? "Move to Trash" : "Clean", systemImage: plan.onlyTrash ? "trash" : "sparkles")
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(items.isEmpty)
            }
        }
    }
}

// MARK: - Cleaning

private struct CleaningStep: View {
    let done: Int
    let total: Int

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            ZStack {
                Circle().stroke(Theme.selection.opacity(0.15), lineWidth: 8)
                Circle()
                    .trim(from: 0, to: total == 0 ? 0 : Double(done) / Double(total))
                    .stroke(Theme.selection, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.smooth, value: done)
                Text("\(done)/\(total)")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .frame(width: 120, height: 120)
            Text("Moving items to the Trash…").font(.title3.weight(.semibold))
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Result

private struct ResultStep: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingFree = false

    var body: some View {
        let record = model.lastCleanup
        let freed = record?.state == .freed
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 22) {
                    SuccessMark()
                        .padding(.top, 34)
                    VStack(spacing: 6) {
                        AnimatedBytes(bytes: record?.bytes ?? 0)
                            .font(.system(size: 52, weight: .bold, design: .rounded))
                            .foregroundStyle(freed ? Theme.safe : Theme.accent)
                        Text(freed ? "freed on your Mac" : headline(record))
                            .font(.title3.weight(.medium))
                            .foregroundStyle(Theme.secondaryText)
                            .multilineTextAlignment(.center)
                    }

                    if freed, let report = model.report {
                        FreeSpaceNow(before: model.freeBeforeCleanup ?? report.availableBytes, after: report.availableBytes, total: report.totalBytes)
                    } else if !freed, (record?.trashedBytes ?? 0) > 0 {
                        Text("Space from items in the Trash comes back when they leave it. Free it now, or let the Trash empty as usual.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: 440)
                    }

                    if let record, let script = record.adminScript {
                        AdminScriptCard(script: script, items: record.adminItems)
                    }

                    if let record, !record.failures.isEmpty {
                        Card(padding: 14) {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("\(record.failures.count) \(record.failures.count == 1 ? "item was" : "items were") left in place", systemImage: "exclamationmark.triangle.fill")
                                    .font(.headline)
                                    .foregroundStyle(Theme.review)
                                ForEach(record.failures, id: \.self) { failure in
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(failure.title).font(.callout.weight(.medium))
                                        Text(failure.reason).font(.caption).foregroundStyle(Theme.secondaryText)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: 480)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 20)
            }

            if confirmingFree, let record {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.review)
                    Text("Permanently remove these \(record.entries.filter(\.wasTrashed).count) items from the Trash? Undo won't be possible. Anything else in your Trash stays.")
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .background(Theme.review.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 28)
                .padding(.bottom, 10)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            SheetFooter {
                if freed {
                    Button("Done") { model.showCleanup = false }
                        .buttonStyle(PrimaryButtonStyle())
                        .keyboardShortcut(.defaultAction)
                } else if confirmingFree {
                    Button("Keep in Trash") { withAnimation(.snappy) { confirmingFree = false } }
                        .controlSize(.large)
                    Button("Remove from Trash") {
                        withAnimation(.snappy) { confirmingFree = false }
                        model.freeSpaceFromLastCleanup()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                } else {
                    Button("Undo") { model.undoLastCleanup() }
                        .controlSize(.large)
                        .disabled(!(record?.entries.contains(where: \.wasTrashed) ?? false))
                        .help("Puts back everything that went to the Trash. Tool clean-ups can't be undone.")
                    Spacer().frame(width: 8)
                    Button("Done") { model.showCleanup = false }
                        .controlSize(.large)
                        .keyboardShortcut(.cancelAction)
                    Button {
                        withAnimation(.snappy) { confirmingFree = true }
                    } label: {
                        Label("Free Up Space Now", systemImage: "sparkles")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(!(record?.entries.contains(where: \.wasTrashed) ?? false))
                }
            }
        }
    }
}

private func headline(_ record: CleanupRecord?) -> String {
    guard let record else { return "" }
    switch (record.commandBytes > 0, record.trashedBytes > 0) {
    case (true, true): return "\(ByteFormat.string(record.commandBytes)) freed by tools, \(ByteFormat.string(record.trashedBytes)) moved to the Trash"
    case (true, false): return "freed by the tools' own clean-up"
    default: return "moved to the Trash"
    }
}

/// How the selected items will be cleaned: Trash (undoable), the tool's own command, or an admin script.
private struct CleanupPlan {
    var trash = 0
    var tools = 0
    var admin = 0

    init(_ items: [Finding]) {
        for item in items {
            if let command = item.cleanupCommand, ToolLocator.find(command.tool) != nil {
                tools += 1
            } else if item.paths.contains(where: Cleaner.needsAdmin) {
                admin += 1
            } else {
                trash += 1
            }
        }
    }

    var onlyTrash: Bool { tools == 0 && admin == 0 }

    var summary: String {
        if onlyTrash { return "nothing is deleted, and Undo puts it all back" }
        var parts: [String] = []
        if trash > 0 { parts.append("\(trash) to the Trash") }
        if tools > 0 { parts.append("\(tools) by \(tools == 1 ? "its" : "their") own tool") }
        if admin > 0 { parts.append("\(admin) \(admin == 1 ? "needs" : "need") your password") }
        return parts.joined(separator: " · ")
    }
}

/// How one item will be cleaned, shown under it in the review list.
private struct CleanupMethodLabel: View {
    let finding: Finding

    var body: some View {
        if let command = finding.cleanupCommand, ToolLocator.find(command.tool) != nil {
            Label("\(command.display) · can't be undone", systemImage: "terminal")
                .font(.caption2)
                .foregroundStyle(Theme.review)
        } else if finding.paths.contains(where: Cleaner.needsAdmin) {
            Label("needs your password · goes into a script you run", systemImage: "lock")
                .font(.caption2)
                .foregroundStyle(Theme.review)
        }
    }
}

/// Items only an administrator can remove: the script, and the command to run it.
private struct AdminScriptCard: View {
    @Environment(AppModel.self) private var model
    let script: String
    let items: [CleanupRecord.Entry]
    @State private var copied = false

    var body: some View {
        let command = "sudo bash " + Shell.quote(script)
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Label("\(items.count) \(items.count == 1 ? "item needs" : "items need") your password", systemImage: "lock.fill")
                    .font(.headline)
                ForEach(items, id: \.original) { item in
                    Text(abbreviate(item.original)).font(.system(.caption, design: .monospaced)).foregroundStyle(Theme.secondaryText)
                }
                Text("Sift wrote a script that removes exactly these. Read it, then run this in Terminal:")
                    .font(.callout)
                    .foregroundStyle(Theme.secondaryText)
                HStack(spacing: 8) {
                    Text(command)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 6)
                    Button("Show Script") { model.reveal([script]) }
                    Button {
                        model.copy(command)
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                }
                .padding(10)
                .background(Theme.sidebar, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .frame(maxWidth: 480)
    }
}

/// A check that draws its circle and then pops the checkmark in.
private struct SuccessMark: View {
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().fill(Theme.safe.opacity(0.12))
            Circle()
                .trim(from: 0, to: drawn ? 1 : 0)
                .stroke(Theme.safe, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: "checkmark")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(Theme.safe)
                .scaleEffect(drawn ? 1 : 0.3)
                .opacity(drawn ? 1 : 0)
        }
        .frame(width: 96, height: 96)
        .onAppear {
            if reduceMotion { drawn = true } else {
                withAnimation(.smooth(duration: 0.6)) { drawn = true }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Free space before and after, so the gain is visible on the disk itself.
private struct FreeSpaceNow: View {
    let before: Int64
    let after: Int64
    let total: Int64

    var body: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Free space").font(.headline)
                    Spacer()
                    Text(ByteFormat.string(before)).foregroundStyle(Theme.secondaryText).monospacedDigit()
                    Image(systemName: "arrow.right").font(.caption).foregroundStyle(Theme.secondaryText)
                    AnimatedBytes(bytes: after).font(.headline).foregroundStyle(Theme.safe)
                }
                GeometryReader { geo in
                    let width = geo.size.width
                    let fractionBefore = Double(before) / Double(max(total, 1))
                    let fractionAfter = Double(after) / Double(max(total, 1))
                    ZStack(alignment: .trailing) {
                        Capsule().fill(Theme.otherUsed)
                        Capsule().fill(Theme.safe).frame(width: width * fractionAfter)
                        Capsule().fill(Theme.free).frame(width: width * fractionBefore)
                    }
                }
                .frame(height: 10)
                Text("Green is the space this cleanup gave back.").font(.caption).foregroundStyle(Theme.secondaryText)
            }
        }
        .frame(maxWidth: 480)
    }
}

private struct SheetFooter<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 10) {
            Spacer()
            content
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(Theme.surface)
        .overlay(alignment: .top) { Rectangle().fill(Theme.separator).frame(height: 1) }
    }
}
