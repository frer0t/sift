# Sift design

## Palette: Riverbed

Warm stone grays with a deep teal accent: sand and water, the way a sieve sorts gold from gravel.

Every color has a light and a dark value and switches with the system appearance.

- **Values:** `Sources/SiftCore/Palette.swift` (plain sRGB, so tests can check them)
- **SwiftUI colors:** `Sources/Sift/Theme.swift`. Views use `Theme.accent`, `Theme.safe` and so on, never `.green`, `.orange` or hex literals.
- **Contrast:** `Tests/SiftCoreTests/PaletteTests.swift` fails the build if any text or status color drops below 4.5:1 on the surface or sidebar, in either mode. It already caught the first draft's green and amber (4.48 and 4.21 on the sidebar), which were darkened to the values below.

| Token | Light | Dark | Use |
|---|---|---|---|
| `accent` | `#0F7480` | `#4CC6CF` | Buttons, selection, links, icons. The only brand color inside the app. |
| `onAccent` | `#FFFFFF` | `#0F1414` | Text on `accent`. Dark mode needs dark text on the light teal. |
| `selection` | `#0F7480` | `#0F7480` | Selected sidebar row. Same deep teal in both modes because macOS draws white text and icons on it. |
| `sidebar` | `#EFEBE4` | `#1F1D1B` | Sidebar, quiet panels, code boxes |
| `canvas` | `#F7F5F1` | `#1A1917` | Page background behind cards |
| `surface` | `#FFFFFF` | `#24221F` | Cards, tables |
| `text` | `#1E1C19` | `#F1EEE8` | Body text and numbers |
| `secondaryText` | `#66615A` | `#ADA79E` | Captions, paths, timestamps |
| `separator` | `#E2DDD4` | `#34312D` | Dividers and borders |
| `safe` | `#1A7045` | `#4CC38A` | Rebuildable items |
| `review` | `#955600` | `#E5A13F` | Items a person should check |
| `danger` | `#C2362F` | `#F07167` | Security findings only |
| `otherUsed` | `#C4BDB2` | `#57524B` | Capacity bar: used space Sift didn't flag |
| `free` | `#E8E3DA` | `#2F2C28` | Capacity bar: free space |
| `gold` | `#E0A53A` | `#EDBB55` | Icon and logo only |

## Category colors

One color per category, used in the sunburst, legend, treemap, size bars and category icons. Taken from the validated data-viz palette, in an order that passes colorblind (deutan, protan) separation and the normal-vision floor for every neighbouring pair in both modes, including last-to-first around the sunburst. Green, amber and red are left out so a category never looks like a status.

| Category | Hue | Light | Dark |
|---|---|---|---|
| Project dependencies & builds | aqua | `#1BAF7A` | `#199E70` |
| Package & build caches | blue | `#2A78D6` | `#3987E5` |
| Leftovers from removed apps | magenta | `#E87BA4` | `#D55181` |
| Duplicate tools & versions | violet | `#6250D6` | `#9085E9` |
| Large downloads | orange | `#EB6834` | `#D95926` |

Aqua and magenta are under 3:1 on white in light mode, so every slice also has a visible label (sunburst hover, legend, list).

## Rules

1. **Status colors mean one thing each.** Green is always "safe to clear", amber "review first", red "danger". Never use them for decoration, and always pair them with a label or icon, never color alone.
2. **One accent.** Teal marks what you can act on: buttons, selection, links, category icons.
3. **Gold is brand-only.** It appears in the icon and logo and never as a state in the app, so it can't be confused with amber "review".
4. **Primary buttons use `PrimaryButtonStyle`.** macOS's prominent style always draws white text, which fails contrast on the dark-mode teal.
5. **New colors go in `Palette` first**, with light and dark values, then get a `Theme` name and a contrast test if people read them.

## Cleaning flow

1. **Select:** round checkboxes on rows. Defaults are conservative: package caches and dependencies of projects untouched for two weeks.
2. **Bar:** a floating material capsule appears whenever something is ticked: count, size, Clear, **Review & Clean** (⌘↩).
3. **Review sheet:** grouped by category with subtotals; untick anything; one honest note (Trash, Undo, how things come back).
4. **Payoff:** a drawn checkmark and a big count-up number. "Moved to the Trash" until the space is really free; then "freed on your Mac" with a before/after bar. Never claim space that isn't free yet.
5. **Irreversible steps confirm inline**, in plain words, saying what stays untouched.

Cleaning methods are labelled per item in the review sheet: Trash (undoable), the tool's own command ("pnpm store prune · can't be undone"), or "needs your password". The header counts each kind and only promises Undo when everything goes to the Trash.

## Security page

1. **Band:** teal brand band with a check shield when clear; `threatBand` red with an exclamation shield when a threat is open. Headline says the count ("1 threat found"), never "your Mac is safe".
2. **Advice first:** when any threat exists, a red-tinted card above the list says to assume passwords were seen and how to rotate them.
3. **Finding cards:** kind icon, severity pill (Threat / Check this / Good to know, each with its own icon so color isn't the only signal), plain reasons as bullets, a 4 pt severity edge on the left. Hidden scripts show decoded, monospaced, with contacted hosts as red chips, labelled "decoded by Sift, never run".
4. **Actions:** one button per card. Threats get a red **Stop & Remove**; everything else deep teal. Removing anything asks first and says what is kept (Quarantine copy, `authorized_keys` backup). System-wide items become a script, same handoff as cleaning.
5. **What Sift checked:** every check listed even when clean, plus how far back macOS logs reach, so "nothing found" is never overstated.
6. **Overview:** a security card below the tiles when clear; it moves above them, red, when there's a threat. The cleanup selection bar is hidden on the security page.

Deep teal (`selection`) is for fills only; text and icons on the canvas use `accent`, which stays readable in dark mode.

## Type

- **In the app:** SF Pro, the macOS system font, at the standard text styles (`.title2`, `.headline`, `.body`, `.callout`, `.caption`).
- **Numbers:** `.monospacedDigit()` so sizes line up in tables and don't jitter when they change.
- **Brand and website:** Bricolage Grotesque for the wordmark and headlines.

## Voice

| Principle | Say | Not |
|---|---|---|
| Say what it is, then what to do | "Installed JavaScript packages. Rebuild with pnpm install." | "Junk files detected!" |
| Calm, even about danger | "This login item runs hidden code. Review it." | "Your Mac is infected!!" |
| The person decides | "Nothing is deleted until you confirm." | "Optimizing your Mac…" |

## Brand

- **Tagline:** Keep what matters.
- **Description:** A disk and security audit for developers' Macs. Sift explains what's using space, cleans only what can be rebuilt, and flags login items that shouldn't be there.
- **Idea:** panning for gold. Swirl away the sand, keep what's worth keeping.
- **Wordmark:** "Sift" in Bricolage Grotesque Bold, with the dot over the i drawn as a gold grain. Stone ink (`text`) on light, sand (`text`, dark value) on dark. Clear space around the lockup equals the height of the S.

## App icon

A real 3D object, like Xcode's hammer or Disk Utility: a steel mesh strainer holding gold nuggets while sand falls through, on the Riverbed teal tile. Hand-drawn vector concepts were dropped because they looked like cartoons.

- **Source:** `scripts/render-icon.swift` builds and renders it with SceneKit (physically based steel and gold, studio environment, macOS icon tile and margins).
- **Shipped file:** `Support/AppIcon.icns`, all sizes from 16 to 1024 px. Regenerate with `scripts/make-icon.sh`.
- **Wired in:** `CFBundleIconFile` in `Support/Info.plist`; `scripts/build-app.sh` copies it into the app.

Rendering lessons, kept so they aren't relearned:
- Build the bowl from two single-sided skins (outer and inner). SceneKit shades both sides of a double-sided surface with the same normals, which lit the wrong side.
- Light metal like a product photo: a mostly dark studio with a few light strips, plus a teal floor so the underside picks up the tile's color.
- Give the gold its own light (`categoryBitMask`) so it shines without washing out the steel.
