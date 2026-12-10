import ClearlySystem
import ClearlyTestSupport
import Foundation
import Testing

@testable import ClearlyCore

struct UnusedAppsDetectorTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  private func days(_ n: Double) -> Date { now.addingTimeInterval(-n * 86_400) }

  private func run(
    _ home: TempHome, lastUsed: Date?, name: String? = "Foo", apple: Bool = false,
    owned: Bool = true, running: Bool = false
  ) async throws -> [Finding] {
    let url = try home.dir("Applications/Foo.app")
    try home.file("Applications/Foo.app/Contents/blob", bytes: 100)
    let app = InstalledApp(
      url: url, bundleID: "com.foo.app", fileName: "Foo.app", bundleName: name,
      lastUsed: lastUsed, ownedByCurrentUser: owned, isApple: apple)
    let ctx = ScanContext(
      home: home.url,
      processes: FakeProcessList(bundleIDs: running ? ["com.foo.app"] : []),
      apps: FakeInstalledApps(apps: [app]), queries: FakeQueryRunner(), now: now)
    return await UnusedAppsDetector().detect(in: ctx)
  }

  @Test func flagsAppNotUsedIn200Days() async throws {
    let home = try TempHome()
    let found = try await run(home, lastUsed: days(200))
    withExtendedLifetime(home) {
      #expect(found.count == 1)
      #expect(found[0].id == "unused:com.foo.app")
      #expect(found[0].title == "Foo")
      #expect(found[0].category == .apps)
      #expect(found[0].group == "Apps")
      #expect(found[0].safety == .review)
      #expect(found[0].regrowth == .gone)
      #expect(found[0].action == .trash)
      #expect(found[0].explanation.hasPrefix("Last opened "))
      #expect(found[0].ifDeleted == "Foo goes to the Trash. You can reinstall it from its website.")
      #expect(found[0].bytes > 0)
    }
  }

  @Test func ignoresRecentlyUsed() async throws {
    let home = try TempHome()
    let found = try await run(home, lastUsed: days(10))
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func flagsNeverUsed() async throws {
    let home = try TempHome()
    let found = try await run(home, lastUsed: nil, name: nil)
    withExtendedLifetime(home) {
      #expect(found.count == 1)
      #expect(found[0].explanation == "Never opened")
      #expect(found[0].title == "Foo")
    }
  }

  @Test func skipsAppleAndRootOwned() async throws {
    let home = try TempHome()
    let apple = try await run(home, lastUsed: days(300), apple: true)
    let root = try await run(home, lastUsed: days(300), owned: false)
    withExtendedLifetime(home) {
      #expect(apple.isEmpty)
      #expect(root.isEmpty)
    }
  }

  @Test func runningAppIsKeep() async throws {
    let home = try TempHome()
    let found = try await run(home, lastUsed: days(300), running: true)
    withExtendedLifetime(home) {
      #expect(found.count == 1)
      #expect(found[0].safety == .keep)
      #expect(found[0].keepReason == "Foo is running")
    }
  }
}
