import AppKit
import SiftCore
import SwiftUI

/// The Riverbed palette as SwiftUI colors. Each one switches between its light and dark value
/// with the system appearance. Views use these names, never literal colors.
enum Theme {
    static let accent = color(Palette.accent)
    static let onAccent = color(Palette.onAccent)
    static let selection = color(Palette.selection)
    static let selectionTrack = color(Palette.selectionTrack)
    static let sidebar = color(Palette.sidebar)
    static let canvas = color(Palette.canvas)
    static let surface = color(Palette.surface)
    static let text = color(Palette.text)
    static let secondaryText = color(Palette.secondaryText)
    static let separator = color(Palette.separator)
    static let safe = color(Palette.safe)
    static let review = color(Palette.review)
    static let danger = color(Palette.danger)
    static let otherUsed = color(Palette.otherUsed)
    static let free = color(Palette.free)

    static func color(for category: FindingCategory) -> Color {
        color(Palette.category(category))
    }

    static func color(for safety: Safety) -> Color {
        switch safety {
        case .rebuildable: safe
        case .review: review
        case .keep: secondaryText
        }
    }

    private static func color(_ palette: PaletteColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(rgb: isDark ? palette.dark : palette.light)
        })
    }
}

private extension NSColor {
    convenience init(rgb: UInt32) {
        self.init(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// The main call-to-action button. macOS's prominent style follows the system accent color,
/// so Sift draws its own in brand teal.
struct PrimaryButtonStyle: ButtonStyle {
    /// Smaller padding for the toolbar.
    var compact = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(compact ? .callout.weight(.semibold) : .body.weight(.semibold))
            // Deep teal with white text in both modes, matching the toolbar's Scan button.
            .foregroundStyle(.white)
            .padding(.horizontal, compact ? 12 : 18)
            .padding(.vertical, compact ? 5 : 8)
            .background(Theme.selection, in: RoundedRectangle(cornerRadius: 8))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
    }
}
