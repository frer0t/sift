import AppKit
import SiftCore
import SwiftUI

/// A raised panel on the canvas.
struct Card<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            // The shadow belongs to the card's shape only; on the whole view it would also
            // outline everything inside the card.
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.surface)
                    .shadow(color: .black.opacity(0.05), radius: 10, y: 3)
            }
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.separator))
    }
}

/// An SF Symbol in a soft tinted square, the way System Settings shows icons.
struct IconBadge: View {
    let symbol: String
    var color: Color = Theme.accent
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

/// A byte count that rolls up from zero when it first appears and rolls again when it changes.
struct AnimatedBytes: View {
    let bytes: Int64
    @State private var shown: Int64 = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(bytes == 0 && shown == 0 ? "—" : ByteFormat.string(shown))
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(shown)))
            .onAppear(perform: update)
            .onChange(of: bytes) { update() }
    }

    private func update() {
        guard !reduceMotion else { shown = bytes; return }
        withAnimation(.smooth(duration: 0.9)) { shown = bytes }
    }
}

/// A thin horizontal bar that grows to `fraction` when it appears.
struct GrowingBar: View {
    let fraction: Double
    var color: Color = Theme.accent
    var height: CGFloat = 6
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.free)
                Capsule().fill(color)
                    .frame(width: max(height, geo.size.width * min(max(fraction, 0), 1) * (grown ? 1 : 0)))
                    .opacity(fraction > 0 ? 1 : 0)
            }
        }
        .frame(height: height)
        .onAppear {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.8).delay(0.15)) { grown = true }
        }
    }
}

/// Fades content in and lifts it slightly, optionally after a delay so lists cascade.
private struct AppearIn: ViewModifier {
    let delay: Double
    @State private var visible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible || reduceMotion ? 0 : 10)
            .onAppear {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.45).delay(delay)) { visible = true }
            }
    }
}

/// Highlights a row while the pointer is over it.
private struct HoverHighlight: ViewModifier {
    var cornerRadius: CGFloat = 10
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background(Theme.accent.opacity(hovering ? 0.07 : 0), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .animation(.snappy(duration: 0.15), value: hovering)
            .onHover { hovering = $0 }
    }
}

extension View {
    func appearIn(delay: Double = 0) -> some View { modifier(AppearIn(delay: delay)) }
    func hoverHighlight(cornerRadius: CGFloat = 10) -> some View { modifier(HoverHighlight(cornerRadius: cornerRadius)) }
}

/// A small pill: a colored dot or icon and a label.
struct Pill: View {
    let text: String
    var symbol: String?
    var color: Color = Theme.secondaryText

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.caption2.weight(.bold)) }
            Text(text)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(color.opacity(0.12), in: Capsule())
    }
}

/// A spinning arc, used while scanning.
struct ScanSpinner: View {
    var size: CGFloat = 44
    var lineWidth: CGFloat = 4
    @State private var spinning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(Theme.accent.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: 0.28)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(spinning ? 360 : 0))
        }
        .frame(width: size, height: size)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { spinning = true }
        }
        .accessibilityLabel("Scanning")
    }
}

/// A round checkbox for picking items to clean.
struct SelectionCheck: View {
    let isOn: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .strokeBorder(isOn ? Theme.selection : Theme.secondaryText.opacity(hovering ? 0.8 : 0.45), lineWidth: 1.5)
                    .background(Circle().fill(isOn ? Theme.selection : .clear))
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(.white)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 18, height: 18)
            .contentShape(Rectangle().inset(by: -6))
            .animation(.snappy(duration: 0.15), value: isOn)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovering = $0 }
        .accessibilityLabel(isOn ? "Selected for cleanup" : "Not selected")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}
