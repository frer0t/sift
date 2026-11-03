import Testing
@testable import SiftCore

/// Keeps the Riverbed palette readable: WCAG AA needs 4.5:1 for normal text.
@Suite struct PaletteTests {
    @Test(arguments: Palette.readable.map(\.name))
    func readableOnSurfaceAndSidebar(name: String) throws {
        let color = try #require(Palette.readable.first { $0.name == name }?.color)
        for background in [Palette.surface, Palette.sidebar, Palette.canvas] {
            #expect(Palette.contrast(color.light, background.light) >= 4.5, "\(name) in light mode")
            #expect(Palette.contrast(color.dark, background.dark) >= 4.5, "\(name) in dark mode")
        }
    }

    @Test func buttonLabelsAreReadableOnAccent() {
        #expect(Palette.contrast(Palette.onAccent.light, Palette.accent.light) >= 4.5)
        #expect(Palette.contrast(Palette.onAccent.dark, Palette.accent.dark) >= 4.5)
    }

    @Test func whiteTextIsReadableOnSelectedRows() {
        #expect(Palette.contrast(0xFFFFFF, Palette.selection.light) >= 4.5)
        #expect(Palette.contrast(0xFFFFFF, Palette.selection.dark) >= 4.5)
        #expect(Palette.contrast(0xFFFFFF, Palette.selectionTrack.light) >= 4.5)
    }

    @Test func contrastMatchesKnownValues() {
        #expect(abs(Palette.contrast(0x000000, 0xFFFFFF) - 21) < 0.01)
        #expect(Palette.contrast(0x777777, 0x777777) == 1)
    }

    @Test func categoryColorsAreDistinctAndNotStatusColors() {
        let colors = FindingCategory.allCases.map { Palette.category($0) }
        #expect(Set(colors.map(\.light)).count == colors.count)
        #expect(Set(colors.map(\.dark)).count == colors.count)
        let status = [Palette.safe, Palette.review, Palette.danger]
        for color in colors {
            #expect(!status.contains(color))
        }
    }
}
