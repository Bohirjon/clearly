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

  private func run(_ home: TempHome, apps: [InstalledApp] = []) async -> [Finding] {
    let ctx = ScanContext(
      home: home.url, processes: FakeProcessList(), apps: FakeInstalledApps(apps: apps),
      queries: FakeQueryRunner(), now: Date())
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
}
