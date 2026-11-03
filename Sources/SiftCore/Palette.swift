import Foundation

/// One color with a value for light mode and one for dark mode, as 0xRRGGBB sRGB.
public struct PaletteColor: Sendable, Hashable {
    public let light: UInt32
    public let dark: UInt32

    public init(light: UInt32, dark: UInt32) {
        self.light = light
        self.dark = dark
    }
}

/// Sift's Riverbed palette: warm stone grays with a deep teal accent.
/// Kept in SiftCore as plain values so tests can check contrast; the app turns them into colors in `Theme`.
public enum Palette {
    public static let accent = PaletteColor(light: 0x0F7480, dark: 0x4CC6CF)
    /// Text and icons drawn on top of `accent`.
    public static let onAccent = PaletteColor(light: 0xFFFFFF, dark: 0x0F1414)
    /// Selected sidebar row. Deep teal in both modes, because macOS draws white text on it.
    public static let selection = PaletteColor(light: 0x0F7480, dark: 0x0F7480)
    /// The part of the Scan button not yet filled while scanning: a darker teal under the progress.
    public static let selectionTrack = PaletteColor(light: 0x0A4F57, dark: 0x0A4F57)
    public static let sidebar = PaletteColor(light: 0xEFEBE4, dark: 0x1F1D1B)
    /// The page behind cards: a shade off the card color so cards read as raised.
    public static let canvas = PaletteColor(light: 0xF7F5F1, dark: 0x1A1917)
    public static let surface = PaletteColor(light: 0xFFFFFF, dark: 0x24221F)
    public static let text = PaletteColor(light: 0x1E1C19, dark: 0xF1EEE8)
    public static let secondaryText = PaletteColor(light: 0x66615A, dark: 0xADA79E)
    public static let separator = PaletteColor(light: 0xE2DDD4, dark: 0x34312D)

    // Status colors keep one meaning everywhere and always appear with a label.
    // Light values darkened from the first draft (0x1F7A4D, 0xA35F00) to pass 4.5:1 on the stone sidebar.
    public static let safe = PaletteColor(light: 0x1A7045, dark: 0x4CC38A)
    public static let review = PaletteColor(light: 0x955600, dark: 0xE5A13F)
    public static let danger = PaletteColor(light: 0xC2362F, dark: 0xF07167)

    // Capacity bar segments that aren't findings.
    public static let otherUsed = PaletteColor(light: 0xC4BDB2, dark: 0x57524B)
    public static let free = PaletteColor(light: 0xE8E3DA, dark: 0x2F2C28)

    /// One color per category, for charts, legends and icons. Taken from the validated data-viz
    /// palette in an order that passes colorblind separation for every neighbouring pair in both
    /// modes, including last-to-first around the sunburst. Green, amber and red are left out so
    /// categories never look like a status.
    public static func category(_ category: FindingCategory) -> PaletteColor {
        switch category {
        case .projectClutter: PaletteColor(light: 0x1BAF7A, dark: 0x199E70)  // aqua
        case .packageCaches: PaletteColor(light: 0x2A78D6, dark: 0x3987E5)   // blue
        case .appLeftovers: PaletteColor(light: 0xE87BA4, dark: 0xD55181)    // magenta
        case .toolchain: PaletteColor(light: 0x6250D6, dark: 0x9085E9)       // violet
        case .downloads: PaletteColor(light: 0xEB6834, dark: 0xD95926)       // orange
        }
    }

    /// The security band when a threat is found: deep red, dark in both themes like the teal band.
    /// Three gradient stops, top-left to bottom-right; text on it is always white.
    public static let threatBand: [UInt32] = [0xA8323A, 0x7A1F2A, 0x4A1320]

    /// Brand gold for the icon and logo only. Never a status color in the app.
    public static let gold = PaletteColor(light: 0xE0A53A, dark: 0xEDBB55)

    /// Colors people read: text, links and status labels.
    public static let readable: [(name: String, color: PaletteColor)] = [
        ("text", text), ("secondaryText", secondaryText), ("accent", accent),
        ("safe", safe), ("review", review), ("danger", danger),
    ]

    /// WCAG 2 contrast ratio between two sRGB colors, from 1 to 21.
    public static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    static func luminance(_ rgb: UInt32) -> Double {
        func channel(_ shift: UInt32) -> Double {
            let c = Double((rgb >> shift) & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }
}
