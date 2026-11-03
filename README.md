# Sift

A native macOS app that shows developers what's filling their Mac — project dependencies, package caches, leftovers from removed apps, duplicate toolchains and large downloads — and explains what each item is and whether it's safe to clear.

Version 0.1 only reads. It never deletes anything.

## Run it

```sh
scripts/build-app.sh --open      # builds build/Sift.app and opens it
swift run sift-scan              # the same scan, printed in the terminal
swift run sift-scan --json       # as JSON
swift test                       # run the tests
```

Day to day, work in Xcode: `open Package.swift`, pick the **Sift** scheme, press ⌘R.

For complete results, give Sift Full Disk Access in System Settings → Privacy & Security. Without it macOS hides parts of `~/Library`.

## Layout

| Path | What's there |
|---|---|
| `Sources/SiftCore` | Scanners, models, report export. No UI, fully testable. |
| `Sources/SiftCore/Scanners` | One file per category |
| `Sources/Sift` | The SwiftUI app |
| `Sources/sift-scan` | Command-line runner used during development |
| `Tests/SiftCoreTests` | Tests, including real cases from the cleanup Sift grew out of |
| `docs/PLAN.md` | Decisions, milestones and progress log |
| `docs/SWIFT-FOR-TS-DEVS.md` | Swift and SwiftUI side by side with TypeScript, React Native and Expo |

Scan snapshots are saved to `~/Library/Application Support/Sift/Snapshots`.
