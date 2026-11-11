import CoreServices
import Foundation

/// What's installed, used to decide whether a Library folder still has an owner.
public struct InstalledApps: Sendable {
    /// Lowercased bundle identifiers, including helpers and extensions inside app bundles.
    public var bundleIDs: Set<String>
    /// The first two parts of each bundle ID (`com.microsoft`), so a vendor's shared folders count as owned.
    public var vendors: Set<String>
    /// App names, lowercased letters and digits only.
    public var names: Set<String>
    /// Command-line tools on disk, normalized the same way, since CLIs keep folders in Library too.
    public var commands: Set<String>
    /// Names of macOS's own frameworks, system apps and daemons, which keep plain-named folders in Library.
    public var systemNames: Set<String>
    /// Asks macOS whether an app with this bundle ID exists anywhere on disk. Replaced in tests.
    public var isRegistered: @Sendable (String) -> Bool

    public init(
        bundleIDs: Set<String> = [],
        names: Set<String> = [],
        commands: Set<String> = [],
        systemNames: Set<String> = [],
        isRegistered: @escaping @Sendable (String) -> Bool = { _ in false }
    ) {
        self.bundleIDs = Set(bundleIDs.map { $0.lowercased() })
        self.vendors = Set(self.bundleIDs.compactMap(LeftoverMatcher.vendor(of:)))
        self.names = Set(names.map(LeftoverMatcher.normalize))
        self.commands = Set(commands.map(LeftoverMatcher.normalize))
        self.systemNames = Set(systemNames.map(LeftoverMatcher.normalize))
        self.isRegistered = isRegistered
    }

    /// LaunchServices knows every app macOS has seen, wherever it lives: Downloads, a build
    /// folder, an external drive. Apps sitting in the Trash don't count.
    static func launchServicesKnows(_ bundleID: String) -> Bool {
        guard let urls = LSCopyApplicationURLsForBundleIdentifier(bundleID as CFString, nil)?.takeRetainedValue() as? [URL] else {
            return false
        }
        return urls.contains { !$0.path.contains("/.Trash/") && FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Names of macOS components: frameworks, system apps and daemons.
    static func systemComponentNames() -> Set<String> {
        let fm = FileManager.default
        var names: Set<String> = []
        let folders = ["/System/Library/Frameworks", "/System/Library/PrivateFrameworks", "/System/Library/CoreServices",
                       "/System/Library/CoreServices/Applications", "/usr/libexec", "/usr/sbin", "/System/Library/PreferencePanes",
                       "/Library/Developer/PrivateFrameworks", "/System/Applications", "/System/Applications/Utilities"]
        for folder in folders {
            for entry in (try? fm.contentsOfDirectory(atPath: folder)) ?? [] {
                names.insert((entry as NSString).deletingPathExtension)
            }
        }
        return names
    }

    /// Reads every app bundle in the usual places, plus helpers nested inside them.
    public static func discover(home: String) -> InstalledApps {
        let fm = FileManager.default
        let roots = ["/Applications", "/Applications/Utilities", home + "/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Setapp"]
        var ids: Set<String> = []
        var names: Set<String> = []

        func record(_ appPath: String) {
            if let bundle = Bundle(path: appPath) {
                if let id = bundle.bundleIdentifier { ids.insert(id) }
                if let name = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String { names.insert(name) }
            }
            names.insert(((appPath as NSString).lastPathComponent as NSString).deletingPathExtension)
        }

        for root in roots {
            guard let entries = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for entry in entries where entry.hasSuffix(".app") {
                let app = root + "/" + entry
                record(app)
                // Login helpers, XPC services and extensions own containers of their own.
                guard let walker = fm.enumerator(atPath: app + "/Contents") else { continue }
                while let sub = walker.nextObject() as? String {
                    if walker.level > 4 { walker.skipDescendants(); continue }
                    if sub.hasSuffix(".app") || sub.hasSuffix(".appex") || sub.hasSuffix(".xpc") {
                        record(app + "/Contents/" + sub)
                    }
                }
            }
        }

        let commandDirs = ["/usr/local/bin", "/opt/homebrew/bin", "/usr/bin", home + "/.local/bin", home + "/.cargo/bin", home + "/.bun/bin"]
            + ((try? fm.contentsOfDirectory(atPath: home + "/.nvm/versions/node")) ?? []).map { home + "/.nvm/versions/node/\($0)/bin" }
        var commands = Set(commandDirs.flatMap { (try? fm.contentsOfDirectory(atPath: $0)) ?? [] })
        // macOS ships `/usr/bin/java` and friends as placeholders that only offer to install Java.
        // Without a JDK they say nothing about what's installed.
        let jdks = (try? fm.contentsOfDirectory(atPath: "/Library/Java/JavaVirtualMachines")) ?? []
        if !jdks.contains(where: { $0.hasSuffix(".jdk") }) {
            commands.subtract(["java", "javac", "jar", "jshell", "javadoc", "jarsigner", "javaws", "keytool", "jconsole"])
        }

        // Sift's own data belongs to Sift, wherever it's run from.
        if let me = Bundle.main.bundleIdentifier { ids.insert(me) }
        names.insert("Sift")

        return InstalledApps(
            bundleIDs: ids,
            names: names,
            commands: commands,
            systemNames: systemComponentNames(),
            isRegistered: launchServicesKnows
        )
    }
}

public enum LeftoverMatcher {
    /// Folder names macOS creates for itself without a `com.apple` prefix.
    static let systemNames: Set<String> = [
        "addressbook", "animoji", "callhistorydb", "callhistorytransactions", "cloudkit", "crashreporter",
        "diagnosticreports", "dock", "familycircled", "fileprovider", "geoservices", "homekit", "icdd",
        "knowledge", "mobilesync", "networkserviceproxy", "sharedfilelist", "syncservices", "spotlight",
        "askpermissiond", "nsurlsessiond", "akd", "assistant", "siri", "metadata", "identityservices",
        "accounts", "applemediaservices", "appstore", "contextstoreagent", "dmd", "photos", "quicklook",
        "safari", "screentime", "storeagent", "videosubscriptionsd", "web", "webkit", "accessibility",
        "audio", "cachedelete", "coreparsec", "containers", "group", "logs", "ubiquity",
        // Seen on real Macs; most are daemons whose binaries live deep inside frameworks.
        "byhost", "icloud", "sync", "mobilemeaccounts", "knowledgeagent", "diagnosticsagent", "mbuseragent", "pbs",
        "icloudmailagent", "locationaccessstored", "ssu", "caches", "stickersd", "trustedpeershelper",
        "identityservicesd", "transparencyd", "accountsd", "syncdefaultsd", "appplaceholdersyncd", "smsmigrator",
        "controlcenter", "clouddocs", "baseband", "nobackup", "familycircle", "ilifemediabrowser", "devicelink",
        "privacypreservingmeasurement", "appanalytics", "contentdelivery", "passkit", "gamekit", "diskimages",
        "coresimulator", "apmexperimentsuitename", "apmanalyticssuitename", "discrecording", "jetpackcache",
    ]

    /// Reduces a Library entry to the identifier it was named after.
    /// `UBF8T346G9.Office` → `office`, `group.net.whatsapp.WhatsApp.shared` → `net.whatsapp.whatsapp.shared`.
    public static func key(for entry: String) -> String {
        var name = entry
        for suffix in [".plist", ".savedState", ".binarycookies"] where name.hasSuffix(suffix) {
            name.removeLast(suffix.count)
        }
        var parts = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if parts.count > 1, isTeamID(parts[0]) { parts.removeFirst() }
        // Apps write both `group.` and `groups.` (Apple's Podcasts uses the latter).
        if parts.count > 1, ["group", "groups"].contains(parts[0].lowercased()) { parts.removeFirst() }
        return parts.joined(separator: ".").lowercased()
    }

    /// Apple Developer team IDs are ten uppercase letters and digits.
    static func isTeamID(_ s: String) -> Bool {
        s.count == 10 && s.allSatisfy { $0.isNumber || ($0.isUppercase && $0.isASCII) }
    }

    public static func normalize(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    static func isReverseDNS(_ key: String) -> Bool {
        let parts = key.split(separator: ".")
        // Three or more parts is a bundle ID whatever the domain (`ch.protonvpn.mac`); with two, the first must be a known one.
        if parts.count >= 3 { return parts.allSatisfy { !$0.isEmpty && !$0.contains(" ") } }
        return parts.count == 2 && ["com", "org", "net", "io", "dev", "app", "co", "me", "us", "de", "fr", "ru", "jp", "uk", "ai", "so", "sh", "tv", "ch", "company"].contains(String(parts[0]))
    }

    /// Bundle-ID prefixes macOS uses for its own parts besides `com.apple`.
    static let systemPrefixes = [
        "org.cups.",        // printing
        "is.workflow.",     // Shortcuts
        "tvappservices.",   // TV
    ]

    static func vendor(of bundleID: String) -> String? {
        let parts = bundleID.lowercased().split(separator: ".")
        guard parts.count >= 2 else { return nil }
        return parts[0] + "." + parts[1]
    }

    public static func isSystem(_ entry: String) -> Bool {
        let k = key(for: entry)
        return k.hasPrefix("com.apple") || k.hasPrefix("apple") || k.hasPrefix("systemgroup.")
            || entry.hasPrefix("group.com.apple") || systemNames.contains(normalize(k))
            || systemPrefixes.contains { k.hasPrefix($0) }
    }

    /// Whether something installed still uses this Library entry. Errs on the side of "owned":
    /// a folder wrongly kept costs some space, a folder wrongly removed costs someone's settings.
    public static func isOwned(_ entry: String, by apps: InstalledApps) -> Bool {
        if isSystem(entry) { return true }
        // macOS names some containers with UUIDs; they can't be traced to an app, so leave them alone.
        if UUID(uuidString: (entry as NSString).deletingPathExtension) != nil { return true }
        let k = key(for: entry)

        if isReverseDNS(k) {
            if apps.bundleIDs.contains(k) { return true }
            if apps.bundleIDs.contains(where: { k.hasPrefix($0 + ".") || $0.hasPrefix(k + ".") }) { return true }
            if let vendor = vendor(of: k), apps.vendors.contains(vendor) { return true }
            // Toolchains keep data under their own name, e.g. `org.swift.swiftpm` for `swift`. Whole words
            // only: as prefixes, `/usr/bin/what`, `file` and `shar` would claim WhatsApp and OneDrive.
            let words = k.split(separator: ".").dropFirst().map { normalize(String($0)) }
            if words.contains(where: { $0.count >= 4 && apps.commands.contains($0) }) { return true }
            // An app installed outside the usual folders still owns its data.
            let parts = entry.split(separator: ".").map(String.init)
            let start = parts.count > 1 && isTeamID(parts[0]) ? 1 : 0
            for end in stride(from: parts.count, through: start + 2, by: -1) where apps.isRegistered(parts[start..<end].joined(separator: ".")) {
                return true
            }
            return false
        }

        let n = normalize(k)
        guard n.count >= 3 else { return true }
        if apps.systemNames.contains(n) { return true }
        if apps.names.contains(n) || apps.commands.contains(n) { return true }
        if apps.names.contains(where: { $0.count >= 4 && (n.hasPrefix($0) || $0.hasPrefix(n)) }) { return true }
        // CLIs name caches after themselves plus a suffix, e.g. `claude` keeps `claude-cli-nodejs`.
        if apps.commands.contains(where: { $0.count >= 4 && n.hasPrefix($0) }) { return true }
        if apps.bundleIDs.contains(where: { $0.split(separator: ".").contains { normalize(String($0)) == n } }) { return true }
        return false
    }

    /// Groups entries that belong to the same app: by vendor for bundle-ID names, by name otherwise.
    static func groupKey(for entry: String) -> String {
        let k = key(for: entry)
        if isReverseDNS(k), let vendor = vendor(of: k) { return vendor }
        return normalize(k)
    }
}

public struct AppLeftoverScanner: Scanner {
    public let category = FindingCategory.appLeftovers
    /// Leftovers are listed whatever their size: a 12 KB saved state is still clutter from an app that's gone.
    public var minimumBytes: Int64 = 0

    public init() {}

    /// Folders apps and CLIs create in the home folder. Their names can't be traced to a bundle ID,
    /// so each lists its owners: the folder is a leftover when none of them is installed.
    static let homeFolders: [(path: String, name: String, bundleIDs: [String], commands: [String])] = [
        (".vscode", "VS Code", ["com.microsoft.VSCode"], ["code"]),
        (".cursor", "Cursor", ["com.todesktop.230313mzl4w4u92"], ["cursor"]),
        (".codeium/windsurf", "Windsurf", ["com.exafunction.windsurf"], ["windsurf"]),
        (".kiro", "Kiro", ["dev.kiro.desktop"], ["kiro"]),
        // Antigravity keeps its data inside Gemini CLI's folder, and its settings there too.
        (".gemini", "Gemini CLI", ["com.google.antigravity"], ["gemini"]),
        (".gemini/antigravity", "Antigravity", ["com.google.antigravity"], ["agy", "antigravity"]),
        (".gemini/antigravity-ide", "Antigravity", ["com.google.antigravity"], ["agy", "antigravity"]),
    ]

    /// Home-folder leftovers by app name, skipping folders inside one already reported.
    static func homeLeftovers(home: String, apps: InstalledApps) -> [(name: String, paths: [String])] {
        var found: [(name: String, paths: [String])] = []
        var reported: [String] = []
        for folder in homeFolders {
            let path = home + "/" + folder.path
            guard FileManager.default.fileExists(atPath: path),
                  !reported.contains(where: { path.hasPrefix($0 + "/") }) else { continue }
            let owned = folder.bundleIDs.contains { apps.bundleIDs.contains($0.lowercased()) || apps.isRegistered($0) }
                || folder.commands.contains { apps.commands.contains(LeftoverMatcher.normalize($0)) }
            guard !owned else { continue }
            reported.append(path)
            if let index = found.firstIndex(where: { $0.name == folder.name }) {
                found[index].paths.append(path)
            } else {
                found.append((folder.name, [path]))
            }
        }
        return found
    }

    /// Library folders where apps keep data. Package-manager caches are left to `PackageCacheScanner`.
    static let locations = [
        "Application Support", "Containers", "Group Containers", "Caches", "Preferences",
        "Saved Application State", "HTTPStorages", "WebKit", "Logs", "Application Scripts", "Cookies",
    ]

    public func scan(_ context: ScanContext) async -> ScanOutput {
        var output = ScanOutput()
        let apps = InstalledApps.discover(home: context.home)
        let fm = FileManager.default
        let cacheFolders = Set(PackageCacheScanner.locations.map { ($0.path as NSString).lastPathComponent.lowercased() })
            .union(["homebrew", "pnpm", "yarn", "pip", "cocoapods", "typescript", "node-gyp", "deno", "ms-playwright", "go-build"])

        var groups: [String: [String]] = [:]
        for location in Self.locations {
            let folder = context.home + "/Library/" + location
            guard let entries = try? fm.contentsOfDirectory(atPath: folder) else { continue }
            for entry in entries where !entry.hasPrefix(".") {
                // Name-only entries in these folders are usually background processes, not apps.
                // Plain names in these folders are usually background processes or loose settings files,
                // not apps; only bundle-ID names can be traced to an app that's gone.
                let plainName = !LeftoverMatcher.isReverseDNS(LeftoverMatcher.key(for: entry))
                if plainName, ["HTTPStorages", "WebKit", "Preferences", "Logs", "Cookies"].contains(location) { continue }
                if entry.hasSuffix(".log") { continue }
                if location == "Caches", cacheFolders.contains(entry.lowercased()) { continue }
                guard !LeftoverMatcher.isOwned(entry, by: apps) else { continue }
                groups[LeftoverMatcher.groupKey(for: entry), default: []].append(folder + "/" + entry)
            }
        }

        let home = Self.homeLeftovers(home: context.home, apps: apps)
        let allPaths = groups.values.flatMap { $0 } + home.flatMap(\.paths)
        let sizes = await DiskUsage.bytes(of: allPaths)
        for (name, paths) in home {
            output.findings.append(Finding(
                category: category,
                title: name,
                detail: "\(name) isn't installed. Found in your home folder; it may hold settings or sign-in tokens.",
                paths: paths,
                bytes: paths.reduce(Int64(0)) { $0 + (sizes[$1] ?? 0) },
                safety: .review,
                command: nil,
                modified: paths.compactMap(DiskUsage.modified).max()
            ))
        }
        for (group, paths) in groups {
            let bytes = paths.reduce(Int64(0)) { $0 + (sizes[$1] ?? 0) }
            guard bytes >= minimumBytes else { continue }
            output.findings.append(Finding(
                category: category,
                title: Self.title(for: group, paths: paths),
                detail: Self.detail(for: group, paths: paths),
                paths: paths.sorted(),
                bytes: bytes,
                safety: .review,
                command: nil,
                modified: paths.compactMap(DiskUsage.modified).max()
            ))
        }
        if !FullDiskAccess.isGranted {
            output.notes.append("Without Full Disk Access some Library folders can't be measured, so leftover sizes may be low.")
        }
        return output
    }

    /// A readable app name: `com.microsoft` + `com.microsoft.OneDrive` → "OneDrive (com.microsoft)",
    /// `com.insta360` + `com.insta360.studio` → "Insta360 Studio (com.insta360)".
    static func title(for group: String, paths: [String]) -> String {
        let generic: Set<String> = ["app", "mac", "macos", "shared", "helper", "plus", "pro", "desktop", "group", "debug", "release", "com"]
        // Words that describe a product rather than name it, so they read better after the vendor.
        let descriptors: Set<String> = ["studio", "installer", "client", "launcher", "updater", "agent", "service", "editor", "player"]
        let keys = paths.map { LeftoverMatcher.key(for: ($0 as NSString).lastPathComponent) }
        guard group.contains(".") else {
            return ((paths.first ?? group) as NSString).lastPathComponent
        }
        let vendorName = String(group.split(separator: ".").last ?? Substring(group))
        // Prefer the most common product word across the entries, so one stray helper doesn't name the group.
        let candidates = keys.compactMap { key -> String? in
            key.split(separator: ".").dropFirst(2).map(String.init).first { !generic.contains($0) && $0.count > 2 && $0 != vendorName }
        }
        let counts = Dictionary(candidates.map { ($0, 1) }, uniquingKeysWith: +)
        guard let name = counts.max(by: { ($0.value, $1.key) < ($1.value, $0.key) })?.key else {
            return "\(vendorName.capitalized) (\(group))"
        }
        let original = paths.lazy.map { ($0 as NSString).lastPathComponent }.compactMap { entry in
            entry.split(separator: ".").first { $0.lowercased() == name }
        }.first.map(String.init) ?? name.capitalized
        let vendorOriginal = paths.lazy.map { ($0 as NSString).lastPathComponent }.compactMap { entry in
            entry.split(separator: ".").first { $0.lowercased() == vendorName }
        }.first.map(String.init) ?? vendorName.capitalized
        let product = descriptors.contains(name) ? "\(vendorOriginal.prefix(1).uppercased() + vendorOriginal.dropFirst()) \(original.capitalized)" : original
        return "\(product) (\(group))"
    }

    static func detail(for group: String, paths: [String]) -> String {
        let places = Set(paths.map { (($0 as NSString).deletingLastPathComponent as NSString).lastPathComponent }).sorted()
        var text = group.contains(".")
            ? "No installed app is made by \(group)."
            : "No installed app or command matches this name."
        text += " Found in " + places.joined(separator: ", ") + "."
        if places.contains("Containers") || places.contains("Group Containers") {
            text += " macOS protects Containers folders from the terminal; move them to the Trash in Finder."
        }
        return text
    }
}
