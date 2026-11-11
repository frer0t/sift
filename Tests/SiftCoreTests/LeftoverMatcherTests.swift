import Foundation
import Testing
@testable import SiftCore

/// Cases taken from the 2 Nov 2026 manual cleanup, where loose matching missed real leftovers.
@Suite struct LeftoverMatcherTests {
    let installed = InstalledApps(
        bundleIDs: ["company.thebrowser.Browser", "com.tinyspeck.slackmacgap", "com.todesktop.230313mzl4w4u92", "com.apple.dt.Xcode"],
        names: ["Arc", "Slack", "Cursor", "Xcode", "Insta360 Studio"],
        commands: ["pnpm", "gh", "uv", "claude"]
    )

    @Test func cliCachesNamedAfterTheirCommandAreOwned() {
        #expect(LeftoverMatcher.isOwned("claude-cli-nodejs", by: installed))
        // Short command names don't claim unrelated folders.
        #expect(!LeftoverMatcher.isOwned("ghostery", by: installed))
    }

    @Test func keyStripsTeamIDGroupAndSuffix() {
        #expect(LeftoverMatcher.key(for: "UBF8T346G9.Office") == "office")
        #expect(LeftoverMatcher.key(for: "group.net.whatsapp.WhatsApp.shared") == "net.whatsapp.whatsapp.shared")
        #expect(LeftoverMatcher.key(for: "com.superlist.superlist.plist") == "com.superlist.superlist")
        #expect(LeftoverMatcher.key(for: "75TY9UT8AY.com.TickTick.task.mac") == "com.ticktick.task.mac")
    }

    @Test func uninstalledAppsAreLeftovers() {
        for entry in ["com.trendmicro.DrCleanerProPlus", "75TY9UT8AY.com.TickTick.task.mac", "com.microsoft.OneDrive", "JetBrains", "Clicky", "obs-studio",
                      "com.jetbrains.jbr.java.savedState", "com.jetbrains.intellij.ce.savedState"] {
            #expect(!LeftoverMatcher.isOwned(entry, by: installed), "\(entry) should be a leftover")
        }
    }

    @Test func installedAppsKeepTheirData() {
        for entry in ["company.thebrowser.Browser", "Arc", "Slack", "com.todesktop.230313mzl4w4u92.ShipIt", "Insta360", "pnpm", "com.tinyspeck.slackmacgap.plist"] {
            #expect(LeftoverMatcher.isOwned(entry, by: installed), "\(entry) belongs to something installed")
        }
    }

    @Test func appleAndSystemFoldersAreNeverLeftovers() {
        for entry in ["com.apple.geod", "group.com.apple.notes", "243LU875E5.groups.com.apple.podcasts", "GeoServices", "Animoji", "familycircled", "CrashReporter"] {
            #expect(LeftoverMatcher.isOwned(entry, by: InstalledApps()), "\(entry) is macOS's own")
        }
    }

    @Test func sameVendorCountsAsOwned() {
        let apps = InstalledApps(bundleIDs: ["com.microsoft.edgemac"])
        #expect(LeftoverMatcher.isOwned("com.microsoft.OneDrive", by: apps))
    }

    @Test func groupsByVendorOrName() {
        #expect(LeftoverMatcher.groupKey(for: "com.superlist.superlist.app.plist") == "com.superlist")
        #expect(LeftoverMatcher.groupKey(for: "group.com.superlist.superlist.firebase.plist") == "com.superlist")
        #expect(LeftoverMatcher.groupKey(for: "obs-studio") == "obsstudio")
    }

    @Test func titlesReadLikeAppNames() {
        let paths = ["/x/Preferences/com.microsoft.OneDrive.plist", "/x/Application Support/com.microsoft.OneDriveUpdater"]
        #expect(AppLeftoverScanner.title(for: "com.microsoft", paths: paths) == "OneDrive (com.microsoft)")

        let insta = ["/x/HTTPStorages/com.insta360.studio", "/x/WebKit/com.insta360.studio", "/x/Application Scripts/com.insta360.com.studio.Insta360QuickLookHost.preview"]
        #expect(AppLeftoverScanner.title(for: "com.insta360", paths: insta) == "Insta360 Studio (com.insta360)")
    }

    @Test func tinyLeftoversAreStillListed() {
        #expect(AppLeftoverScanner().minimumBytes == 0)
    }

    @Test func uuidFoldersAreLeftAlone() {
        #expect(LeftoverMatcher.isOwned("67230FFC-668F-4E71-BBD6-DED351E3D887", by: InstalledApps()))
    }

    @Test func macOSComponentsAreNotLeftovers() {
        let apps = InstalledApps(systemNames: ["IDS", "identityservicesd", "GameKit"])
        for entry in ["identityservicesd", "GameKit", "ByHost", "PassKit", "stickersd"] {
            #expect(LeftoverMatcher.isOwned(entry, by: apps), "\(entry) is part of macOS")
        }
    }

    @Test func appsInstalledOutsideApplicationsStillOwnTheirData() {
        let apps = InstalledApps(isRegistered: { $0 == "dev.frerot.est" })
        #expect(LeftoverMatcher.isOwned("dev.frerot.est", by: apps))
        #expect(LeftoverMatcher.isOwned("dev.frerot.est.savedState", by: apps))
        #expect(!LeftoverMatcher.isOwned("com.docker.docker", by: apps))
    }

    @Test func macOSPartsOutsideComAppleAreNotLeftovers() {
        for entry in ["org.cups.PrintingPrefs.plist", "group.is.workflow.my.app", "group.tvappservices.container"] {
            #expect(LeftoverMatcher.isOwned(entry, by: InstalledApps()), "\(entry) is part of macOS")
        }
    }

    @Test func toolchainDataBelongsToTheToolchain() {
        let apps = InstalledApps(commands: ["swift"])
        #expect(LeftoverMatcher.isOwned("org.swift.swiftpm", by: apps))
    }

    @Test func homeFoldersOfRemovedAppsAreLeftovers() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        defer { try? FileManager.default.removeItem(atPath: home) }
        for folder in [".vscode", ".kiro/skills", ".gemini/antigravity", ".gemini/antigravity-ide", ".cursor"] {
            try FileManager.default.createDirectory(atPath: home + "/" + folder, withIntermediateDirectories: true)
        }
        // Gemini CLI is installed and Cursor is, but Antigravity, VS Code and Kiro are gone.
        let apps = InstalledApps(bundleIDs: ["com.todesktop.230313mzl4w4u92"], commands: ["gemini"])
        let found = AppLeftoverScanner.homeLeftovers(home: home, apps: apps)
        #expect(found.map(\.name) == ["VS Code", "Kiro", "Antigravity"])
        #expect(found.last?.paths.count == 2)
        // With nothing installed, Gemini's folder is reported once, not again for what's inside it.
        let none = AppLeftoverScanner.homeLeftovers(home: home, apps: InstalledApps())
        #expect(none.map(\.name) == ["VS Code", "Cursor", "Kiro", "Gemini CLI"])
    }

    @Test func systemCommandsDoNotClaimAppsStartingWithTheirName() {
        let apps = InstalledApps(commands: ["what", "file", "find", "calendar", "shar", "open", "java"])
        for entry in ["group.net.whatsapp.WhatsApp.shared", "net.whatsapp.WhatsApp", "com.microsoft.OneDrive.FileProvider",
                      "com.microsoft.OneDrive.FinderSync", "com.microsoft.Outlook.CalendarWidget", "com.microsoft.SharePoint-mac",
                      "com.culturedcode.ThingsMac.ShareExtension"] {
            #expect(!LeftoverMatcher.isOwned(entry, by: apps), "\(entry) should be a leftover")
        }
        #expect(LeftoverMatcher.isOwned("net.java.openjdk.cmd", by: apps))
    }

    @Test func bundleIDsWithAnyCountryDomainAreGroupedByVendor() {
        #expect(LeftoverMatcher.key(for: "J6S6Q257EK.group.ch.protonvpn.mac") == "ch.protonvpn.mac")
        #expect(LeftoverMatcher.groupKey(for: "J6S6Q257EK.group.ch.protonvpn.mac") == "ch.protonvpn")
    }
}
