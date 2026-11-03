import AppKit
import SiftCore
import SwiftUI

/// The security audit: anything that starts by itself, who can sign in, and what changes settings.
struct SecurityView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                SecurityBand()
                VStack(alignment: .leading, spacing: 20) {
                    if let report = model.security {
                        let attention = report.findings.filter { $0.severity != .info }
                        let info = report.findings.filter { $0.severity == .info }
                        if report.findings.contains(where: { $0.severity == .danger }) {
                            AfterThreatCard()
                        }
                        if !attention.isEmpty {
                            SectionTitle(title: "Needs your attention", count: attention.count)
                            ForEach(attention) { SecurityFindingCard(finding: $0) }
                        }
                        if !info.isEmpty {
                            SectionTitle(title: "Good to know", count: info.count)
                            ForEach(info) { SecurityFindingCard(finding: $0) }
                        }
                        ChecksCard(report: report)
                    } else if !model.isAuditing {
                        ContentUnavailableView {
                            Label("Not checked yet", systemImage: "checkmark.shield")
                        } description: {
                            Text("Sift looks at what starts by itself, who can sign in over SSH, and installed profiles.")
                        } actions: {
                            Button("Check Now") { Task { await model.audit() } }
                                .buttonStyle(PrimaryButtonStyle())
                        }
                        .padding(.top, 40)
                    }
                }
                .padding(28)
                .frame(maxWidth: 980)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Theme.canvas)
        .navigationTitle("Security")
    }
}

// MARK: - Band

private struct SecurityBand: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let threats = model.openThreats.count
        let warnings = model.openSecurityFindings.filter { $0.severity == .warning }.count
        ZStack {
            if threats > 0 { ThreatBackground() } else { BrandBackground() }
            HStack(spacing: 28) {
                ShieldMark(state: model.isAuditing ? .checking : threats > 0 ? .threat : .clear)
                VStack(alignment: .leading, spacing: 10) {
                    Text(headline(threats: threats, warnings: warnings))
                        .font(.system(size: 40, weight: .bold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Text(subtitle(threats: threats))
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 14) {
                        Button {
                            Task { await model.audit() }
                        } label: {
                            Label(model.isAuditing ? "Checking…" : "Check Again", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(OnBrandButtonStyle())
                        .disabled(model.isAuditing)
                        if let date = model.security?.date {
                            Text("Checked \(date.formatted(.relative(presentation: .named)))")
                                .font(.callout)
                                .foregroundStyle(.white.opacity(0.7))
                        }
                    }
                    .padding(.top, 6)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 34)
            .frame(maxWidth: 980)
        }
        .frame(maxWidth: .infinity)
    }

    private func headline(threats: Int, warnings: Int) -> String {
        if model.isAuditing, model.security == nil { return "Checking your Mac" }
        if threats > 0 { return threats == 1 ? "1 threat found" : "\(threats) threats found" }
        if warnings > 0 { return "No threats, \(warnings) to check" }
        return "No threats found"
    }

    private func subtitle(threats: Int) -> String {
        if threats > 0 {
            return "Something on this Mac hides code and runs it in the background. Remove it below, then change your passwords."
        }
        return "Nothing starts by itself that hides code, downloads and runs scripts, or comes from an unknown developer."
    }
}

/// The same sand-and-grain backdrop as the brand, in deep red, for when something is wrong.
private struct ThreatBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: Palette.threatBand.map { Color(rgb: $0) },
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [.white.opacity(0.14), .clear], center: .topLeading, startRadius: 0, endRadius: 520)
        }
    }
}

private struct ShieldMark: View {
    enum State { case checking, clear, threat }
    let state: State
    @SwiftUI.State private var spinning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(0.1))
            Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1)
            if state == .checking {
                Circle()
                    .trim(from: 0, to: 0.22)
                    .stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .padding(6)
                    .rotationEffect(.degrees(spinning ? 360 : 0))
                    .onAppear {
                        guard !reduceMotion else { return }
                        withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) { spinning = true }
                    }
            }
            Image(systemName: symbol)
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
        }
        .frame(width: 148, height: 148)
        .accessibilityHidden(true)
    }

    private var symbol: String {
        switch state {
        case .checking: "shield.lefthalf.filled"
        case .clear: "checkmark.shield.fill"
        case .threat: "exclamationmark.shield.fill"
        }
    }
}

// MARK: - Findings

private struct SectionTitle: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.title3.weight(.semibold))
            Text("\(count)")
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Theme.text.opacity(0.08), in: Capsule())
        }
        .padding(.top, 4)
    }
}

extension Severity {
    var color: Color {
        switch self {
        case .danger: Theme.danger
        case .warning: Theme.review
        case .info: Theme.accent
        }
    }

    var symbol: String {
        switch self {
        case .danger: "exclamationmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .info: "info.circle.fill"
        }
    }
}

extension SecurityFinding.Kind {
    var symbol: String {
        switch self {
        case .launchItem: "power.circle"
        case .sshKey: "key"
        case .profile: "gearshape.2"
        case .scheduledTask: "calendar.badge.clock"
        }
    }
}

private struct SecurityFindingCard: View {
    @Environment(AppModel.self) private var model
    let finding: SecurityFinding
    @State private var showScript: Bool
    @State private var confirming = false

    init(finding: SecurityFinding) {
        self.finding = finding
        _showScript = State(initialValue: finding.severity == .danger)
    }

    var body: some View {
        let result = model.fixResults[finding.id]
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                IconBadge(symbol: finding.kind.symbol, color: finding.severity.color, size: 40)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Pill(text: finding.severity.label, symbol: finding.severity.symbol, color: finding.severity.color)
                        if let modified = finding.modified {
                            Text("Added \(modified.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                    Text(finding.title)
                        .font(.headline)
                        .lineLimit(2)
                        .textSelection(.enabled)
                    Text(finding.summary)
                        .font(.callout)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !finding.reasons.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(finding.reasons, id: \.self) { reason in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(finding.severity.color).frame(width: 5, height: 5).offset(y: -2)
                            Text(reason).font(.callout).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.leading, 54)
            }

            if let decoded = finding.decoded {
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) { showScript.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .rotationEffect(.degrees(showScript ? 90 : 0))
                            Text("What the hidden script does").font(.callout.weight(.semibold))
                            Text("decoded by Sift, never run")
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if showScript {
                        if !finding.contacts.isEmpty {
                            HStack(spacing: 6) {
                                Text("Talks to").font(.caption).foregroundStyle(Theme.secondaryText)
                                ForEach(finding.contacts, id: \.self) { host in
                                    Text(host)
                                        .font(.caption.monospaced().weight(.semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Theme.danger.opacity(0.12), in: Capsule())
                                        .foregroundStyle(Theme.danger)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                        ScrollView(.horizontal) {
                            Text(decoded)
                                .font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 220)
                        .background(Theme.text.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.separator))
                    }
                }
                .padding(.leading, 54)
            }

            Divider().padding(.leading, 54)

            HStack(spacing: 12) {
                if let path = finding.path {
                    Text((path as NSString).abbreviatingWithTildeInPath)
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Button {
                        model.reveal([path])
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                    .help("Show in Finder")
                }
                Spacer(minLength: 12)
                if let result {
                    ResultLabel(result: result)
                } else if model.fixing == finding.id {
                    ProgressView().controlSize(.small)
                } else {
                    Button(actionTitle) {
                        if needsConfirmation { confirming = true } else { Task { await model.fix(finding) } }
                    }
                    .buttonStyle(FixButtonStyle(color: finding.severity == .danger ? Theme.danger : Theme.selection))
                }
            }
            .padding(.leading, 54)

            if case .script(let path)? = result {
                ScriptHandoff(path: path).padding(.leading, 54)
            } else if case .manual(let steps)? = result {
                Text(steps)
                    .font(.callout)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.text.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(.leading, 54)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.surface)
                .shadow(color: .black.opacity(0.05), radius: 10, y: 3)
        }
        .overlay(alignment: .leading) {
            // A colored edge marks how serious it is without tinting the whole card.
            UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 14, style: .continuous)
                .fill(finding.severity.color)
                .frame(width: 4)
                .opacity(finding.severity == .info ? 0 : 1)
        }
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.separator))
        .opacity(isDone(result) ? 0.7 : 1)
        .confirmationDialog(confirmTitle, isPresented: $confirming) {
            Button(actionTitle, role: .destructive) { Task { await model.fix(finding) } }
        } message: {
            Text(confirmMessage)
        }
    }

    private var actionTitle: String {
        switch finding.kind {
        case .launchItem: finding.severity == .danger ? "Stop & Remove" : "Remove"
        case .sshKey: "Remove Key"
        case .profile, .scheduledTask: "Show Steps"
        }
    }

    private var needsConfirmation: Bool {
        finding.kind == .launchItem || finding.kind == .sshKey
    }

    private var confirmTitle: String {
        finding.kind == .sshKey ? "Remove this SSH key?" : "Stop and remove this item?"
    }

    private var confirmMessage: String {
        if finding.kind == .sshKey {
            return "It won't be able to sign in to this Mac any more. Sift saves a backup of authorized_keys first."
        }
        if let path = finding.path, !path.hasPrefix(NSHomeDirectory()) {
            return "It's installed for every user, so Sift writes a short script for you to read and run with your password."
        }
        return "Sift stops it, moves its file to the Trash and keeps a copy in Sift's Quarantine folder. Nothing it contains is run."
    }

    private func isDone(_ result: RemediationResult?) -> Bool {
        if case .removed? = result { return true }
        return false
    }
}

private struct FixButtonStyle: ButtonStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(color, in: RoundedRectangle(cornerRadius: 8))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

private struct ResultLabel: View {
    let result: RemediationResult

    var body: some View {
        switch result {
        case .removed:
            Label("Removed", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.safe)
                .font(.callout.weight(.semibold))
        case .script:
            Label("Needs your password", systemImage: "lock.fill").foregroundStyle(Theme.review)
                .font(.callout.weight(.semibold))
        case .manual:
            Label("Steps below", systemImage: "list.bullet").foregroundStyle(Theme.secondaryText)
                .font(.callout.weight(.semibold))
        case .failed(let reason):
            Label(reason, systemImage: "xmark.octagon.fill").foregroundStyle(Theme.danger)
                .font(.callout)
                .lineLimit(2)
        }
    }
}

/// The command to run an admin script, with a way to read it first.
private struct ScriptHandoff: View {
    @Environment(AppModel.self) private var model
    let path: String

    var body: some View {
        let command = "sudo bash \(Shell.quote(path))"
        VStack(alignment: .leading, spacing: 8) {
            Text("Read the script, then paste this into Terminal:").font(.callout)
            HStack {
                Text(command)
                    .font(.caption.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer()
                Button("Show Script") { model.reveal([path]) }
                Button("Copy") { model.copy(command) }
            }
            .padding(10)
            .background(Theme.text.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

/// Removing malware doesn't undo what it already took.
private struct AfterThreatCard: View {
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            IconBadge(symbol: "key.horizontal", color: Theme.danger, size: 38)
            VStack(alignment: .leading, spacing: 6) {
                Text("After removing it, assume your passwords were seen").font(.headline)
                Text("Malware like this can read saved passwords, browser sessions, SSH keys and API tokens. From another device, change your important passwords, sign out other sessions, and replace keys and tokens. Then turn on two-factor sign-in where you can.")
                    .font(.callout)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.danger.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.danger.opacity(0.25)))
    }
}

// MARK: - What was checked

private struct ChecksCard: View {
    let report: SecurityReport

    var body: some View {
        Card(padding: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text("What Sift checked")
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 6)
                ForEach(report.checks, id: \.self) { check in
                    Row(symbol: "checkmark.circle.fill", color: Theme.safe, title: check.title, detail: check.detail)
                }
                Row(symbol: "clock.arrow.circlepath", color: Theme.review, title: "How far back Sift can see", detail: logsDetail)
                Row(symbol: "eye", color: Theme.accent, title: "Read only",
                    detail: "Sift reads these items and decodes hidden scripts as text. It never runs them.")
            }
        }
    }

    private var logsDetail: String {
        guard let date = report.logsReachBack else {
            return "macOS didn't say how old its logs are, so earlier activity can't be checked."
        }
        let days = max(1, Calendar.current.dateComponents([.day], from: date, to: report.date).day ?? 0)
        return "macOS keeps logs back to \(date.formatted(date: .abbreviated, time: .omitted)) (\(days) days). Anything that happened and cleaned up after itself before then can't be seen."
    }

    private struct Row: View {
        let symbol: String
        let color: Color
        let title: String
        let detail: String

        var body: some View {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: symbol).foregroundStyle(color).frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.medium))
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
    }
}

// MARK: - Overview card

/// On the overview: a quiet row when all is well, a loud one when something is wrong.
struct SecuritySummaryCard: View {
    @Environment(AppModel.self) private var model
    @State private var hovering = false

    var body: some View {
        let threats = model.openThreats.count
        let warnings = model.openSecurityFindings.filter { $0.severity == .warning }.count
        let color = threats > 0 ? Theme.danger : warnings > 0 ? Theme.review : Theme.safe
        Button {
            model.navigate(to: .security)
        } label: {
            HStack(spacing: 14) {
                IconBadge(symbol: threats > 0 ? "exclamationmark.shield.fill" : "checkmark.shield.fill", color: color, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(threats: threats, warnings: warnings)).font(.headline)
                    Text(detail(threats: threats))
                        .font(.callout)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                }
                Spacer(minLength: 12)
                if model.isAuditing {
                    ProgressView().controlSize(.small)
                } else if threats > 0 {
                    Text("Review")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Theme.danger, in: RoundedRectangle(cornerRadius: 8))
                } else {
                    Image(systemName: "chevron.right").foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(threats > 0 ? AnyShapeStyle(Theme.danger.opacity(0.08)) : AnyShapeStyle(Theme.surface))
                    .shadow(color: .black.opacity(hovering ? 0.1 : 0.05), radius: hovering ? 14 : 10, y: 3)
            }
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(threats > 0 ? Theme.danger.opacity(0.35) : hovering ? color.opacity(0.5) : Theme.separator))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovering = $0 }
        .animation(.snappy(duration: 0.18), value: hovering)
    }

    private func title(threats: Int, warnings: Int) -> String {
        if model.security == nil { return model.isAuditing ? "Checking security…" : "Security not checked yet" }
        if threats > 0 { return threats == 1 ? "1 threat found on this Mac" : "\(threats) threats found on this Mac" }
        if warnings > 0 { return "No threats · \(warnings) \(warnings == 1 ? "item" : "items") to check" }
        return "No threats found"
    }

    private func detail(threats: Int) -> String {
        guard let report = model.security else { return "Login items, SSH keys, profiles and scheduled tasks." }
        if threats > 0 { return "A background item hides code and runs it. Remove it and change your passwords." }
        return "Checked login items, SSH keys, profiles and scheduled tasks \(report.date.formatted(.relative(presentation: .named)))."
    }
}
