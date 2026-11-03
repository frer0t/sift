import AppKit
import SiftCore
import SwiftUI

/// One window, no sidebar: Overview is home and categories open from it. The toolbar holds
/// a jump bar of breadcrumbs and the Scan action.
struct ContentView: View {
    @Environment(AppModel.self) private var model

    /// Home and scanning fill the whole window with the brand backdrop, title bar included.
    private var immersive: Bool {
        model.isScanning || (model.screen == .overview && model.report == nil)
    }

    var body: some View {
        ZStack {
            // A scan takes over the whole window; old results would be misleading while it runs.
            if model.isScanning {
                ScanningScreen()
            } else {
                switch model.screen {
                case .overview:
                    OverviewView()
                case .category(let category):
                    CategoryView(category: category)
                        .id(category)
                case .security:
                    SecurityView()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.canvas)
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .toolbar {
            // Breadcrumbs handle navigation; ⌘[ and ⌘] stay in the menu for the keyboard.
            ToolbarItem(placement: .navigation) {
                JumpBar()
            }
            // A flexible space pushes Scan to the far right; without a window title,
            // macOS would otherwise line every item up after the breadcrumbs.
            ToolbarItemGroup(placement: .automatic) {
                Spacer()
                // Home has its own big Scan button, and a running scan fills the window.
                if !immersive { ScanButton() }
            }
        }
        .toolbarBackground(immersive ? .hidden : .automatic, for: .windowToolbar)
        .toolbarColorScheme(immersive ? .dark : nil, for: .windowToolbar)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshAccess()
        }
        .safeAreaInset(edge: .bottom) {
            // Cleanup selection has nothing to do with the security page and would cover its buttons.
            if !model.selected.isEmpty, model.report != nil, !model.isScanning, model.screen != .security {
                SelectionBar()
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.25), value: model.selected.isEmpty)
        .sheet(isPresented: Bindable(model).showCleanup) {
            CleanupView()
                .environment(model)
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: Bindable(model).showOnboarding) {
            OnboardingView()
                .environment(model)
                .interactiveDismissDisabled()
        }
        .task { await DebugSnapshots.runTour(model: model) }
    }
}

/// Breadcrumbs like Xcode's jump bar: Overview › Category ▾ › Item.
/// Each crumb is clickable; the category crumb is a menu for jumping to any other category.
private struct JumpBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 2) {
            Crumb(isCurrent: model.screen == .overview) {
                model.navigate(to: .overview)
            } label: {
                HStack(spacing: 6) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 18, height: 18)
                    Text("Overview")
                }
            }

            if model.screen == .security {
                Separator()
                Label("Security", systemImage: "checkmark.shield")
                    .labelStyle(.titleAndIcon)
                    .padding(.horizontal, 6)
            }

            if case .category(let category) = model.screen {
                Separator()
                Menu {
                    ForEach(Array(FindingCategory.allCases.enumerated()), id: \.element) { index, other in
                        Button {
                            model.navigate(to: .category(other))
                        } label: {
                            Label(menuTitle(other), systemImage: other.symbol)
                        }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 2)")), modifiers: .command)
                    }
                } label: {
                    // Toolbars show labels as icons only by default; the jump bar needs the name.
                    Label(category.title, systemImage: category.symbol)
                        .labelStyle(.titleAndIcon)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.visible)
                .fixedSize()
                .help("Jump to another category")

                if let finding = model.currentFinding, finding.category == category {
                    Separator()
                    Text(finding.title)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 260, alignment: .leading)
                        .padding(.horizontal, 6)
                        .transition(.opacity.combined(with: .move(edge: .leading)))
                }
            }
        }
        .font(.callout.weight(.medium))
        .animation(.snappy(duration: 0.2), value: model.currentFinding?.id)
    }

    private func menuTitle(_ category: FindingCategory) -> String {
        guard let bytes = model.report?.bytes(in: category), bytes > 0 else { return category.title }
        return "\(category.title)  ·  \(ByteFormat.string(bytes))"
    }
}

private struct Crumb<Label: View>: View {
    let isCurrent: Bool
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Theme.text.opacity(hovering && !isCurrent ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .foregroundStyle(isCurrent ? Theme.text : Theme.secondaryText)
        .onHover { hovering = $0 }
    }
}

private struct Separator: View {
    var body: some View {
        Image(systemName: "chevron.compact.right")
            .font(.callout)
            .foregroundStyle(Theme.secondaryText.opacity(0.7))
    }
}

/// The main action: a teal pill that fills up with progress while a scan runs.
private struct ScanButton: View {
    @Environment(AppModel.self) private var model
    @State private var hovering = false
    @State private var pressed = false

    var body: some View {
        let total = Double(FindingCategory.allCases.count)
        let progress = model.isScanning ? Double(model.finishedCategories.count) / total : 1

        Button {
            Task { await model.scan() }
        } label: {
            HStack(spacing: 7) {
                if model.isScanning {
                    ProgressView().controlSize(.small).tint(.white)
                    Text("Scanning \(model.finishedCategories.count)/\(FindingCategory.allCases.count)")
                        .monospacedDigit()
                        .contentTransition(.numericText())
                } else {
                    Image(systemName: "sparkle.magnifyingglass").font(.body.weight(.bold))
                    Text(model.report == nil ? "Scan This Mac" : "Scan Again")
                }
            }
            .font(.body.weight(.semibold))
            // Deep teal with white text in both modes; the bright dark-mode accent looked washed out here.
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 34)
            .background {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        // While scanning the darker track shows how much is left.
                        Capsule().fill(model.isScanning ? Theme.selectionTrack : Theme.selection)
                        Capsule()
                            .fill(Theme.selection)
                            // A soft highlight across the top gives the pill some depth.
                            .overlay(LinearGradient(colors: [.white.opacity(0.2), .clear], startPoint: .top, endPoint: .bottom))
                            .clipShape(Capsule())
                            .frame(width: max(geo.size.height, geo.size.width * progress))
                    }
                }
            }
            .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 1).blendMode(.plusLighter))
            .clipShape(Capsule())
            .shadow(color: Theme.selection.opacity(hovering ? 0.5 : 0.3), radius: hovering ? 9 : 5, y: 2)
            .brightness(hovering && !model.isScanning ? 0.05 : 0)
            .scaleEffect(pressed ? 0.96 : 1)
            .animation(.snappy(duration: 0.18), value: hovering)
            .animation(.snappy(duration: 0.12), value: pressed)
            .animation(.smooth(duration: 0.4), value: model.finishedCategories.count)
        }
        .buttonStyle(PressReporting(pressed: $pressed))
        .disabled(model.isScanning)
        .onHover { hovering = $0 }
        .help("Scan this Mac (⌘R)")
        .accessibilityLabel(model.isScanning ? "Scanning" : "Scan this Mac")
    }
}

/// A plain button style that reports whether it's held down, so the label can animate a press.
private struct PressReporting: ButtonStyle {
    @Binding var pressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { pressed = configuration.isPressed }
    }
}

/// Floats at the bottom whenever something is ticked: how much, and the way to clean it.
private struct SelectionBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let count = model.selectedFindings.count
        HStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(count) \(count == 1 ? "item" : "items") selected").font(.callout.weight(.semibold))
                AnimatedBytes(bytes: model.selectedBytes).font(.caption).foregroundStyle(Theme.secondaryText)
            }
            Button("Clear") { model.clearSelection() }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.secondaryText)
            Button {
                model.reviewCleanup()
            } label: {
                Label("Review & Clean", systemImage: "sparkles")
            }
            .buttonStyle(PrimaryButtonStyle())
            .keyboardShortcut(.return, modifiers: .command)
            .fixedSize()
        }
        .fixedSize()
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.separator))
        .shadow(color: .black.opacity(0.15), radius: 18, y: 6)
    }
}
