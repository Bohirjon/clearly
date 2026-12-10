import ClearlySystem
import ClearlyTestSupport
import Foundation
import Testing

@testable import ClearlyCore

struct AppLeftoversDetectorTests {
  private func app(
    _ bundleID: String, file: String, name: String? = nil, exe: String? = nil
  ) -> InstalledApp {
    InstalledApp(
      url: URL(fileURLWithPath: "/Applications/\(file)"), bundleID: bundleID, fileName: file,
      bundleName: name, executable: exe)
  }

  // Scan clock a month on, so fresh test folders count as idle
  private func run(
    _ home: TempHome, apps: [InstalledApp] = [], now: Date = Date().addingTimeInterval(30 * 86400)
  ) async -> [Finding] {
    let ctx = ScanContext(
      home: home.url, processes: FakeProcessList(), apps: FakeInstalledApps(apps: apps),
      queries: FakeQueryRunner(), now: now)
    return await AppLeftoversDetector().detect(in: ctx)
  }

  @Test func flagsReverseDNSFolderWithNoApp() async throws {
    let home = try TempHome()
    try home.file("Library/Application Support/com.foo.Bar/data", bytes: 100)
    let found = await run(home)
    withExtendedLifetime(home) {
      #expect(found.count == 1)
      #expect(found[0].id == "leftovers:com.foo.Bar")
      #expect(found[0].title == "Bar (not installed)")
      #expect(found[0].category == .leftovers)
      #expect(found[0].safety == .review)
      #expect(found[0].regrowth == .gone)
      #expect(found[0].action == .trash)
    }
  }

  @Test func keepsKnownSharedWriters() async throws {
    let home = try TempHome()
    try home.file("Library/Caches/io.branch.network.cache/data", bytes: 100)
    try home.file("Library/Application Support/org.graalvm.polyglot/data", bytes: 100)
    let found = await run(home)
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func skipsAppsWithRecentlyChangedFolders() async throws {
    let home = try TempHome()
    let old = Date().addingTimeInterval(-30 * 86400)
    for rel in [
      "Library/Application Support/com.foo.Old", "Library/Application Support/com.foo.Mixed",
    ] {
      try home.file("\(rel)/data", bytes: 100, modified: old)
      try FileManager.default.setAttributes(
        [.modificationDate: old], ofItemAtPath: home.url.appending(path: rel).path)
    }
    try home.file("Library/Caches/com.foo.Mixed/fresh", bytes: 100)
    try home.file("Library/Application Support/com.foo.New/fresh", bytes: 100)
    let found = await run(home, now: Date())
    withExtendedLifetime(home) { #expect(found.map(\.id) == ["leftovers:com.foo.Old"]) }
  }

  @Test func ignoresInstalledByBundleID() async throws {
    let home = try TempHome()
    try home.file("Library/Caches/com.foo.Bar/data", bytes: 100)
    let found = await run(home, apps: [app("COM.foo.bar", file: "X.app")])
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func ignoresInstalledByDisplayName() async throws {
    let home = try TempHome()
    try home.file("Library/Application Support/discord/data", bytes: 100)
    try home.file("Library/Application Support/com.a.b.Widget/data", bytes: 100)
    try home.file("Library/Application Support/com.c.d.Tool/data", bytes: 100)
    let found = await run(
      home,
      apps: [
        app("com.hnc.Discord", file: "Discord.app"),
        app("x.y", file: "W.app", name: "com.a.b.Widget"),
        app("x.z", file: "T.app", exe: "com.c.d.Tool"),
      ])
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func ignoresUnknownPlainFolder() async throws {
    let home = try TempHome()
    try home.file("Library/Application Support/pip/data", bytes: 100)
    let found = await run(home)
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func ignoresAppleFolders() async throws {
    let home = try TempHome()
    try home.file("Library/Caches/com.apple.Safari/data", bytes: 100)
    try home.file("Library/Preferences/com.apple.finder.plist", bytes: 100)
    let found = await run(home)
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func noSubstringFalsePositive() async throws {
    let home = try TempHome()
    try home.file("Library/Containers/com.apple.aiml.RepackagingWorker/data", bytes: 100)
    let found = await run(home, apps: [app("com.kagi.kagimacOS", file: "Orion.app")])
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func stripsTeamIDAndGroupPrefixes() async throws {
    let home = try TempHome()
    try home.file("Library/Group Containers/UBF8T346G9.com.foo.Bar/data", bytes: 100)
    try home.file("Library/Group Containers/group.com.baz.Qux/data", bytes: 100)
    try home.file("Library/Group Containers/group.com.apple.notes/data", bytes: 100)
    let found = await run(home)
    withExtendedLifetime(home) {
      #expect(Set(found.map(\.id)) == ["leftovers:com.foo.Bar", "leftovers:com.baz.Qux"])
    }
  }

  @Test func groupsAllFoldersOfOneApp() async throws {
    let home = try TempHome()
    try home.file("Library/Application Support/com.foo.Bar/a", bytes: 100)
    try home.file("Library/Caches/com.foo.Bar/b", bytes: 100)
    try home.file("Library/Preferences/com.foo.Bar.plist", bytes: 100)
    try home.file("Library/Saved Application State/com.foo.Bar.savedState/c", bytes: 100)
    let found = await run(home)
    withExtendedLifetime(home) {
      #expect(found.count == 1)
      #expect(found[0].paths.count == 4)
      #expect(
        found[0].paths.map(\.url.lastPathComponent).contains("com.foo.Bar.plist"))
    }
  }

  @Test func knownMapFlagsDisplayNameFolder() async throws {
    let home = try TempHome()
    try home.file("Library/Application Support/discord/a", bytes: 100)
    try home.file("Library/Caches/com.hnc.Discord/b", bytes: 100)
    let found = await run(home)
    withExtendedLifetime(home) {
      #expect(found.count == 1)
      #expect(found[0].id == "leftovers:com.hnc.Discord")
      #expect(found[0].title == "discord (not installed)")
      #expect(found[0].paths.count == 2)
    }
  }

  @Test func vendorFolderKeptWhileVendorAppInstalled() async throws {
    let home = try TempHome()
    try home.file("Library/Application Support/Google/a", bytes: 100)
    try home.file("Library/Application Support/JetBrains/a", bytes: 100)
    let kept = await run(
      home,
      apps: [
        app("com.google.Chrome", file: "Google Chrome.app"),
        app("com.jetbrains.intellij", file: "IntelliJ IDEA.app"),
      ])
    let flagged = await run(home)
    withExtendedLifetime(home) {
      #expect(kept.isEmpty)
      #expect(flagged.count == 2)
    }
  }

  @Test func helperOfInstalledAppIgnored() async throws {
    let home = try TempHome()
    try home.file("Library/Application Support/com.foo.Bar.helper/a", bytes: 100)
    let found = await run(home, apps: [app("com.foo.Bar", file: "Bar.app")])
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func skipsEmptyAndLinksAreMeasuredAsLinks() async throws {
    let home = try TempHome()
    try home.dir("Library/Caches/com.foo.Empty")
    let big = try home.file("outside/big", bytes: 1_000_000)
    try home.symlink("Library/Caches/com.foo.Link", to: big.deletingLastPathComponent())
    try home.file("Library/Logs/com.foo.Link/log", bytes: 100)
    let found = await run(home)
    withExtendedLifetime(home) {
      #expect(found.count == 1)
      #expect(found[0].id == "leftovers:com.foo.Link")
      #expect(found[0].bytes < 100_000)
    }
  }

  private func ids(_ paths: [String], apps: [InstalledApp] = []) async throws -> [String] {
    let home = try TempHome()
    for p in paths { try home.file("Library/\(p)/data", bytes: 100) }
    let found = await run(home, apps: apps)
    return withExtendedLifetime(home) { found.map(\.id) }
  }

  @Test func appleNonPrefixedFoldersIgnored() async throws {
    let found = try await ids([
      "Group Containers/243LU875E5.groups.com.apple.podcasts",
      "Group Containers/group.is.workflow.my.app",
      "Group Containers/group.is.workflow.shortcuts",
    ])
    #expect(found.isEmpty)
  }

  @Test func stripsPrefixesRepeatedly() async throws {
    let found = try await ids([
      "Group Containers/group.W5364U7YZB.io.tailscale.shared",
      "Group Containers/W5364U7YZB.group.com.foo.Two",
      "Group Containers/W5364U7YZB.groups.com.foo.Three",
    ])
    #expect(
      Set(found) == [
        "leftovers:io.tailscale.shared", "leftovers:com.foo.Two", "leftovers:com.foo.Three",
      ])
    let kept = try await ids(
      ["Group Containers/group.W5364U7YZB.io.tailscale.shared"],
      apps: [app("io.tailscale.ipn.macsys", file: "Tailscale.app")])
    #expect(kept.isEmpty)
  }

  @Test func siblingIDsOfInstalledVendorIgnored() async throws {
    let outlook = app("com.microsoft.Outlook", file: "Microsoft Outlook.app")
    let kept = try await ids(
      [
        "Group Containers/UBF8T346G9.com.microsoft.oneauth",
        "Group Containers/UBF8T346G9.group.com.microsoft.shared",
        "Preferences/com.microsoft.autoupdate2.plist",
      ], apps: [outlook])
    #expect(kept.isEmpty)
    let perplexity = try await ids(
      ["Group Containers/group.ai.perplexity.app"],
      apps: [app("ai.perplexity.mac", file: "Perplexity.app")])
    #expect(perplexity.isEmpty)
    let other = try await ids(["Caches/com.hnc.Discord"], apps: [outlook])
    #expect(other == ["leftovers:com.hnc.Discord"])
  }

  @Test func keepPrefixesNeverFlagged() async throws {
    let found = try await ids([
      "Preferences/com.android.Emulator.plist", "Caches/jetbrains.db.252",
      "Caches/com.electron.dockerdesktop",
    ])
    #expect(found.isEmpty)
  }

  @Test func broaderVendorMatching() async throws {
    let google = try await ids(
      ["Application Support/Google"], apps: [app("com.google.android.studio", file: "AS.app")])
    #expect(google.isEmpty)
    let brave = try await ids(
      ["Application Support/BraveSoftware"], apps: [app("com.brave.Browser.beta", file: "B.app")])
    #expect(brave.isEmpty)
  }

  @Test func embeddedBundleIDTreatedAsInstalled() async throws {
    let telegram = InstalledApp(
      url: URL(fileURLWithPath: "/Applications/Telegram.app"), bundleID: "ru.keepcoder.Telegram",
      fileName: "Telegram.app", embeddedBundleIDs: ["org.telegram.CallsMediaHelper"])
    let found = try await ids(["Containers/org.telegram.calls.RemoteVideo"], apps: [telegram])
    #expect(found.isEmpty)
  }

  @Test func sharedToolchainIDsNeverFlagged() async throws {
    let found = try await ids([
      "Preferences/org.cups.PrintingPrefs.plist", "Group Containers/group.com.facebook.family",
      "Caches/org.swift.swiftpm", "Preferences/org.sparkle-project.Sparkle.Autoupdate.plist",
      "Preferences/com.xamarin.mlaunch.plist",
    ])
    #expect(found.isEmpty)
  }

  @Test func onlyDirectoriesAndKnownFileTypes() async throws {
    let home = try TempHome()
    try home.file("Library/Logs/warp.log.old.1", bytes: 100)
    try home.file("Library/HTTPStorages/com.x.y.binarycookies", bytes: 100)
    try home.file("Library/Caches/com.x.y/data", bytes: 100)
    let found = await run(home)
    withExtendedLifetime(home) {
      #expect(found.map(\.id) == ["leftovers:com.x.y"])
      #expect(found[0].paths.count == 2)
    }
  }
}
