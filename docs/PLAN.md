# Sift — plan and progress

Sift is a native macOS app for developers. It scans the Mac, explains what is using space and why, cleans it safely, and audits login items for malware.

It grew out of a manual cleanup on 2 Nov 2026 that took this Mac from 70 GB to 103.6 GB free and found a backdoor launch agent. Every scanner below maps to something that cleanup had to do by hand.

## Decisions

| Decision | Choice | Why |
|---|---|---|
| Platform | Native macOS app (SwiftUI) | Full Disk Access, Finder/Trash integration, notifications and code signing work best natively |
| Project shape | Swift package: `SiftCore` library + `Sift` app | Scanners are testable from the terminal with `swift test`; Xcode opens `Package.swift` directly |
| Minimum macOS | 14 (Sonoma) | `@Observable`, modern SwiftUI tables |
| Distribution | Outside the App Store, not sandboxed | A disk tool has to read `~/Library` and project folders |
| Location | `~/Documents/tanjirobro/sift` | |
| Editor | Xcode | Previews, debugger, View Hierarchy and signing in one place |
| Palette | **Riverbed**: warm stone grays, deep teal accent (light `#0F7480`, dark `#4CC6CF`); green/amber/red kept for safe/review/danger. Full token list in `docs/DESIGN.md`. | Picked over Indigo Slate and Berry Graphite; fits the "sifting gold from gravel" story |

## Milestones

### 1. Scan and report (read-only) — done
- [x] Project skeleton, build script for `Sift.app`
- [x] Shell runner that only calls tools by absolute path (lesson: zsh's `log` builtin shadowed `/usr/bin/log`)
- [x] Disk sizes with `du -x` (lesson: mounted simulator images inflated totals)
- [x] Scanner: project clutter (`node_modules`, `.next`, `dist`, `target`, `Pods`, `.build`, `.venv`…), git-ignored check, rebuild hint from the lockfile, repo-aware names
- [x] Scanner: package and build caches (pnpm, npm, Yarn, Gradle, Maven, pip, Cargo, CocoaPods, Homebrew, Playwright, Xcode)
- [x] Scanner: leftovers from uninstalled apps, matched by bundle ID (lesson: loose name matching missed JetBrains and TickTick)
- [x] Scanner: toolchain sprawl (old Homebrew versions, several JDKs/Node/Ruby managers, missing PATH folders)
- [x] Scanner: large downloads (disk images, installers, videos)
- [x] App: overview with capacity and categories, a page per category, Reveal in Finder, copyable commands
- [x] Keep a snapshot per scan to show change since last time (HTML/JSON export later removed)
- [x] Full Disk Access check with a link to System Settings
- [x] `sift-scan` command-line runner for development
- [x] Visual review: `DebugSnapshots` lets Sift photograph its own window in light and dark, no permission needed

### 2. Design: a modern look with its own colors — mostly done
- [x] Choose Sift's palette: Riverbed, now in the app (`Palette.swift`, `Theme.swift`, `docs/DESIGN.md`)
- [x] Light and dark versions of every color, defined once in code so views never hard-code a color; a test enforces 4.5:1 contrast
- [x] App icon: 3D strainer rendered by `scripts/render-icon.swift`, shipped as `Support/AppIcon.icns`
- [x] Brand sheet drafted (wordmark, tagline, voice); recorded in `docs/DESIGN.md`
- [x] Category colors for the five categories, checked with the data-viz palette validator (colorblind and normal-vision separation, both modes)
- [x] Type: SF Pro for text, rounded monospaced digits for sizes so numbers line up and animate cleanly
- [x] Modern macOS feel: cards on a canvas, unified toolbar with breadcrumb jump bar (sidebar removed), icon badges, count-up numbers, growing bars, Scan pill that fills with progress. Page transitions tried and removed at the user's request.
- [x] Disk map: ring on the overview, squarified treemap on every category page
- [ ] "Space over time" chart (Swift Charts) from saved scan snapshots
- [x] First-launch onboarding: what Sift does, that scanning only reads, and a guided Full Disk Access step
- [ ] Previews for every screen in light and dark mode, used for design review
- [ ] Accessibility pass: contrast, VoiceOver labels, Reduce Motion, keyboard navigation
- [ ] `docs/DESIGN.md`: palette, type and brand are recorded; add the component rules (cards, pills, badges, jump bar, Scan pill)

### 3. Cleaning — done
- [x] Review before anything moves; items go to the Trash (never `rm`); undo log in `~/Library/Application Support/Sift/Cleanups`
- [x] Undo puts everything back; "Free Up Space Now" removes only Sift's items from the Trash, after a confirmation
- [x] Safety checks right before each move: only inside home, never top-level folders or `Library/*` roots, nothing in `.git`, no `.env` files, skip what's gone
- [x] Default selection: package caches and dependencies of projects untouched for two weeks; never "review first", Downloads or active projects
- [x] Containers macOS protects are reported with a plain reason instead of failing silently
- [x] Clean caches with each tool's own command where that's better than the Trash (`pnpm store prune`, `brew cleanup`)
- [x] Admin-only removals produced as a script the user can read, then run with `sudo`

### 4. Security audit — done
- [x] Launch agents/daemons: flag `bash -c`, base64, `| osascript`, `curl | sh`, `KeepAlive` with random labels, unsigned programs, temp/hidden paths, dangling programs
- [x] Decode hidden scripts (base64, `character id`, `string id`) to show what they do and which hosts they contact; never run them
- [x] `authorized_keys` (per key, Remote Login state), configuration profiles, cron
- [x] Say how far back macOS logs reach instead of implying "clean"
- [x] Fix: user agents stopped (`launchctl bootout`), copied to Quarantine, Trashed; system agents via admin script; SSH keys removed with a backup; profiles/cron get steps
- [ ] Login Items registered through `SMAppService` / BTM (needs `sfltool dumpbtm` as root)

### 4b. Broader coverage (any developer's Mac, not just this one)
- [ ] Docker / OrbStack / Podman images and volumes (via their own CLIs)
- [ ] Android SDK system images, emulators (AVDs), Flutter/Dart pub cache, Conda envs and pkgs
- [ ] Go module cache, fnm/Volta/asdf/mise/pyenv extra versions, Rust toolchains
- [ ] Old simulator runtimes (`xcrun simctl runtime list`), iOS device backups, IDE caches (JetBrains, VS Code/Cursor)
- [ ] Projects outside Documents/Developer/Projects/Code (configurable folders)

### 5. Monthly scan (opt-in)
- Notify only, never clean on its own
- Its launch agent has a clear name and signature so it can't be mistaken for malware

### 6. Ship
- Signing with a Developer ID, notarization, universal binary (Intel + Apple silicon), a `.dmg` to download

## Progress log
- **2026-11-02** — Milestones 3 and 4 done. Caches with a tool clean through it (`pnpm store prune`, `npm cache clean --force`, `brew cleanup --prune=all`, …), measured before/after; review sheet labels each method and the header says how many go to the Trash, to tools, or need a password. Old Homebrew versions in the Cellar can go to the Trash; `/Library` items go into a readable `sudo` script. Security page (⌘7, jump bar, overview card that jumps above the tiles when there's a threat): red band and shield for threats, decoded script with contacted hosts, Stop & Remove with confirmation, password-rotation advice, "What Sift checked" with log reach-back (30 days on this Mac). `sift-scan --security` for the terminal. This Mac: no threats. 61 tests pass.
- **2026-11-02** — Project created. Plan written.
- **2026-11-02** — Milestone 1 built. 22 tests pass. First real scan of this Mac took 27 s: 22 GB project clutter, 13.7 GB caches, 6.1 GB downloads, 5 app leftovers.
  - The first scan flagged 2 false leftovers: Apple Podcasts (`groups.` prefix, not `group.`) and Claude Code's cache (`claude-cli-nodejs`, named after the `claude` command). Both fixed with tests.
  - Duplicate PATH entries dropped from the report: `/usr/local/bin` appearing twice is normal with Homebrew.
  - Monorepo packages are now named by repo (`rotcrew/apps/web`, not `web`).
- **2026-11-02** — Sunburst: every slice gets a minimum size (categories ~13°, items ~2°) so tiny ones like 147 KB of leftovers are visible and hoverable; labels keep the real sizes. Items that don't fit join "N smaller items".
- **2026-11-02** — Toward 10/10, round 3: immersive Riverbed scenes. Home (big circular Scan button, floating icon, pulse), scanning (takes over the whole window on any page, old results cleared, progress ring around the icon, live "found so far" total streamed from each scanner, category chips lighting up), and a full-width results band ("42 GB found", safe/review stats, white Review & Clean button, sunburst on glass). Toolbar goes transparent with white text on home and scanning. Overview below the band: category tiles, a Macintosh HD card, Biggest items with checkboxes. Free space now matches Finder (includes purgeable space; the difference is explained on the disk card), and "since last scan" isn't shown across the two ways of measuring.
- **2026-11-02** — Toward 10/10, round 2: cleaning. `SiftCore/Cleaner.swift` (Trash, undo, free space, safety refusals; 6 tests on a scratch Trash so nothing real moves). Checkboxes on rows, Select All, a floating material bar ("N items selected · size · Review & Clean"), and a cleanup sheet: review grouped by category, progress ring, payoff with a drawn checkmark and count-up total, Undo, and Free Up Space Now with an inline confirmation and a before/after free-space bar. Checked at the minimum window size. 44 tests.
- **2026-11-02** — Toward 10/10, round 1: validated category colors; overview hero rebuilt around an interactive sunburst (inner ring categories, outer ring each category's biggest items, hover names the slice in the middle, click opens it) with a disk bar, the two key numbers and a clickable category legend that replaces the separate category card; treemap, size bars and icons use category colors, shaded by size, with "review first" items outlined dashed.
- **2026-11-02** — Empty states redesigned: one centered card shape for "all clear" (green check, category-specific title, when it was checked and a "What Sift checked" list; header shows an "All clear" pill), "not scanned" (Scan button in the card) and "no matches" (Clear Search and Filters). Card shadows now apply to the card shape only. Row clicks open items in place; only picks from the treemap or "Biggest items" move an item to the top. Clicking the open item's treemap box again closes it.
- **2026-11-02** — Automatic scrolling removed at the user's request: opening an item moves it to first in the list, and the page stays where it is.
- **2026-11-02** — Opened item now moves to first position in the list (user's choice over scrolling to it); closing returns it to its sorted place.
- **2026-11-02** — Opening a row now scrolls it to the top of the list (from a click, the treemap or "Biggest items"). Bug found on the way: treemap boxes and list rows shared IDs, so `scrollTo` stopped at the treemap box; rows now scroll by their own `row:` IDs, after the open/close layout settles.
- **2026-11-02** — Category page rows fixed: the full-width share tint made the largest row look permanently selected. Size is now a small bar under the number, only one row opens at a time, and the open row gets an outline. Snapshot tour also captures opening one item then another.
- **2026-11-02** — HTML export removed at the user's request (toolbar button, File menu item, `ReportExporter.html` and its test). JSON stays for scan history and `sift-scan --json`.
- **2026-11-02** — Navigation animation removed at the user's request: pages switch instantly, no fade/scale transition and no card cascade on page change. Data animations (disk ring, count-up numbers, growing bars) and onboarding transitions stay.
- **2026-11-02** — Redesign stage 3: first-launch onboarding sheet (welcome, what Sift reads plus a privacy note, Full Disk Access with numbered steps and a live status that flips when access is granted), page dots and slide transitions, Help → Welcome to Sift to reopen it. Large buttons now deep teal with white text in both modes, matching the toolbar pill.
- **2026-11-02** — Navigation redesign: sidebar removed (user preference). Overview is home; Xcode-style jump bar in the toolbar (Overview › Category ▾ › open item), category menu with ⌘2–⌘6, history kept for ⌘[ ⌘] only (no back/forward buttons). Scan is a large deep-teal pill at the far right of the toolbar that fills with progress while scanning; search moved into the category filter row. Leftover scanner now lists every leftover regardless of size (caught `com.jetbrains.jbr.java.savedState`), asks LaunchServices for apps outside /Applications, ignores macOS components, UUID folders, plain-name plists/logs and Java's placeholder commands. 38 tests.
- **2026-11-02** — Redesign stage 2 (category view). Squarified treemap in `SiftCore/Treemap.swift` (5 tests) drawn per category: boxes sized by space, colored by status, hover, click to open the item. Table replaced by rows with share bars that expand in place (Markdown description, command with Copy feedback, every location with Reveal). Filter chips with counts, sort menu, toolbar search, empty and no-match states. "Biggest items" on the overview deep-links to the item, opened and scrolled into view.
- **2026-11-02** — Redesign stage 1 (overview, sidebar, scanning). Cards on a canvas background, animated disk ring with count-up numbers, category rows with growing bars and hover highlight, "Biggest items" list, live scanning checklist and re-scan banner, empty state with promises, Scan button pinned in the sidebar with last-scan time and Full Disk Access status. Added `DebugSnapshots.swift`: `SIFT_SNAPSHOT_DIR=… build/Sift.app/Contents/MacOS/Sift` makes Sift photograph its own window on every screen in light and dark, no Screen Recording permission needed. Next: stage 2 (category view, treemap), stage 3 (onboarding).
- **2026-11-02** — App icon done: 3D strainer rendered with SceneKit (`scripts/render-icon.swift`, `scripts/make-icon.sh`), shipped as `Support/AppIcon.icns`. All earlier concepts deleted.
- **2026-11-02** — Riverbed palette implemented in the app: `Palette.swift` (values), `Theme.swift` (SwiftUI colors, `PrimaryButtonStyle`), every view switched off system green/orange. New contrast test caught the first draft's green and amber failing on the sidebar; darkened to `#1A7045` and `#955600`. 25 tests pass. Brand and four icon concepts saved in `docs/DESIGN.md` and `docs/design/icon-concepts/`.
- **2026-11-02** — Added milestone 2, "Design: a modern look with its own colors", before cleaning. Later milestones renumbered (cleaning 3, security 4, monthly scan 5, ship 6). Onboarding and the app icon moved from "polish" into design.
