# Swift and SwiftUI for TypeScript and Expo developers

A side-by-side reference: what you already do in TypeScript, React Native and Expo, and how the same thing looks in native Apple development. Examples point to real files in Sift where possible.

---

## 1. The toolchain

| Expo / React Native | Native Apple | Notes |
|---|---|---|
| TypeScript | **Swift** | Compiled ahead of time to machine code. No JS engine, no bridge. |
| React components | **SwiftUI views** | |
| Metro bundler | **Swift compiler** (via Xcode or `swift build`) | Builds are slower than Metro reloads; Previews fill the gap. |
| `npx expo start` | **⌘R in Xcode** | Builds and launches the app |
| Fast Refresh | **SwiftUI Previews** (⌥⌘↩) | Live canvas next to the code |
| Expo Go / dev client | Not needed | The app *is* the native app |
| iOS Simulator | **Same iOS Simulator** | Mac apps don't need one; they run on your Mac |
| React Native Debugger / Flipper | **Xcode debugger** + **View Hierarchy** | Breakpoints, variable inspection, a 3D view of your UI |
| Jest | **Swift Testing** (`import Testing`) | ⌘U in Xcode, `swift test` in a terminal |
| `eas build` | **Product → Archive** | |
| `eas submit` | **Distribute App** in the Organizer (or Transporter) | |

## 2. Project files

| Expo project | Sift (Swift package) | What it does |
|---|---|---|
| `package.json` | `Package.swift` | Name, dependencies, targets |
| `node_modules/` | `.build/` | Downloaded and compiled dependencies. Ignored by git. |
| `pnpm add zod` | Xcode → File → Add Package Dependencies, or a line in `Package.swift` | |
| `app.json` (name, bundle ID, version) | `Support/Info.plist` | |
| `app.json` permissions / plugins | **Entitlements** file | Sandbox, network, camera… Sift has none yet. |
| `src/` | `Sources/` | One folder per target |
| `__tests__/` | `Tests/` | |
| `eas.json` | `scripts/build-app.sh` (later: Xcode build settings) | |
| Monorepo packages (`packages/core`, `apps/mobile`) | **Targets**: `SiftCore` (logic) and `Sift` (UI) | Same idea: shared logic in its own module |

## 3. The language

### Variables and types

```ts
// TypeScript
const name = "Sift";          // constant
let count = 0;                // can change
let size: number = 1024;
let path: string | null = null;
```

```swift
// Swift
let name = "Sift"             // constant (Swift's `let` is TS's `const`)
var count = 0                 // can change
var size: Int64 = 1024        // whole numbers and decimals are different types
var path: String? = nil       // `?` = optional, Swift's version of `| null`
```

There's no `undefined`, only `nil`. `Int` and `Double` don't mix without converting: `Double(count) / 2`.

### Null handling

```ts
const first = report?.findings[0]?.title ?? "None";
if (report) { use(report); }
if (!report) return;
```

```swift
let first = report?.findings.first?.title ?? "None"
if let report { use(report) }        // inside the braces, report is non-optional
guard let report else { return }     // early exit; report is non-optional from here on
```

`guard` is the Swift habit for early returns. You'll see it everywhere in Sift's scanners.

### Functions

```ts
function size(of path: string, followLinks = false): number { … }
size("/tmp", true);
const double = (x: number) => x * 2;
```

```swift
func size(of path: String, followLinks: Bool = false) -> Int64 { … }
size(of: "/tmp", followLinks: true)   // arguments are labelled at the call site
let double = { (x: Int) in x * 2 }    // a closure, Swift's arrow function
items.map { $0 * 2 }                  // $0 = first argument, like (x) => x * 2
```

Labels make calls read like sentences: `DiskUsage.bytes(of: path)` in `Sources/SiftCore/DiskUsage.swift`. A `_` in front of a parameter removes its label.

### Arrays and dictionaries

| TypeScript | Swift |
|---|---|
| `items.map(f)` | `items.map(f)` |
| `items.filter(f)` | `items.filter(f)` |
| `items.reduce((a, b) => a + b, 0)` | `items.reduce(0, +)` |
| `items.find(f)` | `items.first(where: f)` |
| `items.some(f)` | `items.contains(where: f)` |
| `[...items].sort((a, b) => b.size - a.size)` | `items.sorted { $0.bytes > $1.bytes }` |
| `Record<string, number>` | `[String: Int64]` |
| `new Set(items)` | `Set(items)` |
| `` `${n} items` `` | `"\(n) items"` |

### Unions become enums

```ts
type Safety = "rebuildable" | "review" | "keep";
type LoadState =
  | { kind: "idle" }
  | { kind: "loaded"; report: ScanReport }
  | { kind: "failed"; message: string };
```

```swift
enum Safety { case rebuildable, review, keep }

enum LoadState {
    case idle
    case loaded(ScanReport)      // a case can carry data
    case failed(String)
}

switch state {                   // the compiler errors if you forget a case
case .idle: …
case .loaded(let report): …
case .failed(let message): …
}
```

Enums can have properties and functions. See `FindingCategory` in `Sources/SiftCore/Models.swift`: each case knows its own `title`, `blurb` and icon.

### Objects: struct vs class

| TypeScript | Swift | When |
|---|---|---|
| `interface Finding { … }` / plain object | **`struct Finding { … }`** | Data. Copied when you pass it, so nobody can change your copy. Use by default. |
| `class Store { … }` | **`class AppModel { … }`** | Shared things with identity, like a store. Passed by reference. |
| `interface Scanner { scan(): … }` | **`protocol Scanner { func scan(…) }`** | A contract several types follow |

Sift's five scanners are structs that all follow the `Scanner` protocol (`Sources/SiftCore/ScanEngine.swift`), the way several classes might implement one TS interface.

### Errors

```ts
try {
  const data = await readFile(path);
} catch (e) {
  console.error(e);
}
const maybe = await readFile(path).catch(() => null);
```

```swift
do {
    let data = try Data(contentsOf: url)
} catch {
    print(error)
}
let maybe = try? Data(contentsOf: url)   // nil instead of throwing
```

Functions that can fail are marked `throws`, and every call to them needs `try`. You can't forget to handle an error by accident.

### async / await

| TypeScript | Swift |
|---|---|
| `async function load(): Promise<Report>` | `func load() async -> Report` |
| `await load()` | `await load()` |
| `const [a, b] = await Promise.all([loadA(), loadB()])` | `async let a = loadA()` · `async let b = loadB()` · `let (x, y) = await (a, b)` |
| `Promise.all(items.map(load))` | `withTaskGroup { … }`. `ScanEngine.run` runs all scanners at once this way. |
| Fire and forget: `load()` without await | `Task { await load() }` |

**Thread safety is checked by the compiler.** `@MainActor` means "only runs on the UI thread" (like code that touches React state). `Sendable` means "safe to share between threads". Swift 6 refuses to compile code that could race. Treat those errors like strict TypeScript errors: annoying, but they catch real bugs.

### Modules and visibility

| TypeScript | Swift |
|---|---|
| `export function …` | `public func …` (visible to other targets) |
| No `export` | Default (`internal`): visible inside the same target |
| Module-private helper | `private` (this type or file only) |
| `import { x } from "./core"` | `import SiftCore`: the whole module, no file paths |

## 4. Components and views

### A component with props

```tsx
// React Native
function Figure({ value, caption }: { value: string; caption: string }) {
  return (
    <View style={{ gap: 2 }}>
      <Text style={{ fontSize: 30, fontWeight: "600" }}>{value}</Text>
      <Text style={{ color: "gray" }}>{caption}</Text>
    </View>
  );
}
<Figure value="103 GB" caption="free" />
```

```swift
// SwiftUI: Sources/Sift/Views/OverviewView.swift
struct Figure: View {
    let value: String
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 30, weight: .semibold))
            Text(caption).foregroundStyle(.secondary)
        }
    }
}
Figure(value: "103 GB", caption: "free")
```

### Layout

| React Native style | SwiftUI |
|---|---|
| `<View>` (column) | `VStack { }` |
| `flexDirection: "row"` | `HStack { }` |
| `position: "absolute"` / layered | `ZStack { }` or `.overlay { }` |
| `gap: 8` | `VStack(spacing: 8)` |
| `justifyContent: "space-between"` | `Spacer()` between items |
| `alignItems: "flex-start"` | `VStack(alignment: .leading)` |
| `padding: 16` | `.padding(16)` |
| `width: 100` / `flex: 1` | `.frame(width: 100)` / `.frame(maxWidth: .infinity)` |
| `<ScrollView>` | `ScrollView { }` |

### Styling: modifiers instead of StyleSheet

```swift
Text("Rebuildable")
    .font(.caption)
    .padding(.horizontal, 8)
    .background(.green.opacity(0.12), in: Capsule())
```

Each modifier wraps the view in a new one, so **order matters**. `.padding().background(.green)` colours the padding too; `.background(.green).padding()` doesn't. There's no stylesheet to share. Reuse comes from making small views, as with React components.

### Conditional rendering and lists

```tsx
{report ? <Summary report={report} /> : <EmptyState />}
{findings.map(f => <Row key={f.id} finding={f} />)}
```

```swift
if let report {
    Summary(report: report)
} else {
    EmptyState()
}
ForEach(findings) { finding in      // items must be Identifiable: their `id` plays React's `key`
    Row(finding: finding)
}
```

### Icons

`@expo/vector-icons` becomes **SF Symbols**: `Image(systemName: "trash")` or `Label("Delete", systemImage: "trash")`. Over 6,000 icons ship with macOS and iOS. Browse them with Apple's free SF Symbols app.

## 5. State

| React | SwiftUI | In Sift |
|---|---|---|
| `const [x, setX] = useState(0)` | `@State private var x = 0` (assign directly: `x = 1`) | `CategoryView.selectedID` |
| Passing `value` + `onChange` to a child | **`@Binding`**, passed with `$x` | `List(selection: $model.selection)` in `ContentView.swift` |
| Context provider / Zustand store | **`@Observable class`** placed with `.environment(model)` | `AppModel` in `AppModel.swift`, attached in `SiftApp.swift` |
| `useContext(StoreContext)` / `useStore()` | `@Environment(AppModel.self) private var model` | Top of `OverviewView` |
| `useMemo(() => total(items), [items])` | A computed property: `var total: Int64 { … }` | `AppModel.freedSinceLastScan` |
| `useEffect(() => { load() }, [])` | `.task { await load() }` (cancelled automatically when the view disappears) | |
| `useEffect(() => …, [dep])` | `.onChange(of: dep) { … }` | `CategoryView` clears the selection when the category changes |

No selectors, no `memo`, no dependency arrays. SwiftUI records which properties each view reads and redraws only those views when they change.

## 6. Navigation

| expo-router | SwiftUI on iOS | SwiftUI on macOS (Sift) |
|---|---|---|
| Stack (`app/_layout.tsx` with `<Stack>`) | `NavigationStack { … }` | |
| `<Link href="/item/1">` | `NavigationLink(value: item) { … }` + `.navigationDestination(for:)` | |
| Tabs (`<Tabs>`) | `TabView { … }` | |
| Drawer / sidebar | | `NavigationSplitView { sidebar } detail: { … }`. See `ContentView.swift`. |
| `Stack.Screen options={{ title }}` | `.navigationTitle("…")` | `.navigationTitle(category.title)` |
| Header buttons | `.toolbar { … }` | The Scan button |

## 7. Tests

```ts
// Jest
describe("matcher", () => {
  test("finds leftovers", () => {
    expect(isOwned("com.tickTick.mac", apps)).toBe(false);
  });
});
```

```swift
// Swift Testing: Tests/SiftCoreTests/LeftoverMatcherTests.swift
@Suite struct LeftoverMatcherTests {
    @Test func uninstalledAppsAreLeftovers() {
        #expect(!LeftoverMatcher.isOwned("com.tickTick.mac", by: installed))
    }
}
```

Run with **⌘U** in Xcode or `swift test`. Click the diamond next to a test in Xcode to run just that one.

## 8. Working in Xcode

**Opening Sift:** `open ~/Documents/tanjirobro/sift/Package.swift`, then pick the **Sift** scheme in the toolbar next to the Run button (the destination should say "My Mac").

| What | Shortcut | Expo equivalent |
|---|---|---|
| Build and run | ⌘R | `npx expo start` + press `i` |
| Stop | ⌘. | Ctrl-C |
| Build only | ⌘B | `tsc --noEmit` |
| Run tests | ⌘U | `pnpm test` |
| Show or hide Previews | ⌥⌘↩ | Fast Refresh |
| Open any file by name | ⇧⌘O | ⌘P in Cursor |
| Jump to definition | ⌃⌘J, or ⌘-click | F12 |
| Docs for a symbol | ⌥-click | Hover |
| Show the console | ⇧⌘Y | Metro logs |
| Inspect the live UI | Debug bar → View Hierarchy button | React DevTools |

**`print()`** is `console.log`. Output appears in the console at the bottom.

**Previews:** add one at the bottom of a view file:

```swift
#Preview {
    SafetyBadge(safety: .review)
        .padding()
}
```

The canvas redraws as you type. If Xcode says it can't preview inside the app target, the fix is to move the views into their own library target, the way `SiftCore` already holds the logic.

## 9. Building and shipping

| Step | Expo | Native |
|---|---|---|
| Identity | Expo account + EAS credentials | **Apple Developer account** ($99/year) with certificates in Xcode → Settings → Accounts |
| App ID | `ios.bundleIdentifier` in `app.json` | `CFBundleIdentifier` in `Info.plist` (Sift: `com.tanjirobro.Sift`) |
| Version | `version` / `buildNumber` | `CFBundleShortVersionString` / `CFBundleVersion` |
| Production build | `eas build -p ios` | Product → **Archive** |
| iOS beta testers | `eas submit` → TestFlight | Organizer → Distribute App → TestFlight |
| Mac app outside the App Store | — | Archive → Distribute → **Developer ID** → Apple **notarizes** it → share the `.app` or a `.dmg` |
| Mac App Store | — | Archive → Distribute → App Store Connect (the app must be sandboxed, which a disk tool like Sift can't fully be) |

Until then, `scripts/build-app.sh` makes a locally signed `Sift.app` that runs on your own Mac.

## 10. Habits that trip up TypeScript developers

1. **`let` means constant.** Use `var` for anything that changes.
2. **Structs are copies.** Changing a struct you received doesn't change the caller's. Store shared state in a class (`AppModel`).
3. **Every `switch` must cover every case.** Adding a case to an enum shows you every place to update. That's a feature.
4. **No implicit number conversion.** `Int64` + `Int` is an error; convert explicitly.
5. **Strings aren't indexed by number.** Use `hasPrefix`, `split`, `contains` or `.first`, not `str[3]`.
6. **Concurrency errors are compile errors.** `@MainActor` and `Sendable` complaints point at real data races.
7. **Force unwrap `!` crashes the app** if the value is nil, unlike TS's `!`, which only silences the type checker. Prefer `if let` / `guard let`.
8. **The UI is a function of state**, as in React. Never try to reach in and change a view; change the state it reads.

## 11. Where each idea lives in Sift

| Concept | File |
|---|---|
| Enums with properties, structs, protocols | `Sources/SiftCore/Models.swift` |
| async/await, task groups, a protocol many types follow | `Sources/SiftCore/ScanEngine.swift` |
| Running other programs safely, thread-safety boxes | `Sources/SiftCore/Shell.swift` |
| String handling, sets, `guard` | `Sources/SiftCore/Scanners/AppLeftoverScanner.swift` |
| App entry point, menus and shortcuts | `Sources/Sift/SiftApp.swift` |
| `@Observable` store, AppKit calls (save panel, Finder) | `Sources/Sift/AppModel.swift` |
| Sidebar navigation, toolbar, bindings | `Sources/Sift/Views/ContentView.swift` |
| Layout, custom drawing with `GeometryReader` | `Sources/Sift/Views/OverviewView.swift` |
| `Table` with sorting, split panes | `Sources/Sift/Views/CategoryView.swift` |
| Tests | `Tests/SiftCoreTests/` |
