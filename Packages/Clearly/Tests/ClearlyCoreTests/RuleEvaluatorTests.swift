import ClearlySystem
import ClearlyTestSupport
import Foundation
import Testing

@testable import ClearlyCore

struct RuleEvaluatorTests {
  private func context(_ home: TempHome, running: Set<String> = []) -> ScanContext {
    ScanContext(
      home: home.url, processes: FakeProcessList(bundleIDs: running),
      apps: FakeInstalledApps(), queries: FakeQueryRunner(), now: Date())
  }

  private func rule(
    _ paths: [String], granularity: Granularity = .whole, minAgeDays: Int = 0, minSizeMB: Int = 0,
    excludeApple: Bool = false, catchAll: Bool = false, inUse: InUseSpec = InUseSpec()
  ) -> Rule {
    Rule(
      id: "t.rule", title: "Test", category: .caches, group: "g", paths: paths,
      granularity: granularity, safety: .safe, regrowth: .regenerates, action: .delete,
      explanation: "e", ifDeleted: "i", minAgeDays: minAgeDays, minSizeMB: minSizeMB,
      excludeApple: excludeApple, catchAll: catchAll, inUse: inUse)
  }

  private func age(_ url: URL, days: Double) throws {
    try FileManager.default.setAttributes(
      [.modificationDate: Date().addingTimeInterval(-days * 86400)], ofItemAtPath: url.path)
  }

  @Test func cancelledEvaluationFindsNothing() async throws {
    let home = try TempHome()
    try home.file("c/a/f", bytes: 100_000)
    try home.file("c/b/f", bytes: 100_000)
    let ctx = context(home)
    let r = rule(["~/c/*"], granularity: .each)
    let task = Task {
      while !Task.isCancelled { await Task.yield() }
      return RuleEvaluator().evaluate(r, in: ctx)
    }
    task.cancel()
    let found = await task.value
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func wholeRuleSumsMatches() throws {
    let home = try TempHome()
    try home.file("c/a/f", bytes: 100_000)
    try home.file("c/b/f", bytes: 100_000)
    let found = RuleEvaluator().evaluate(rule(["~/c/*"]), in: context(home))
    try withExtendedLifetime(home) {
      #expect(found.count == 1)
      let f = try #require(found.first)
      #expect(f.id == "t.rule")
      #expect(f.paths.count == 2)
      #expect(f.bytes >= 200_000)
      #expect(f.source == .rule)
    }
  }

  @Test func eachRuleSplitsMatches() throws {
    let home = try TempHome()
    try home.file("c/a/f", bytes: 100_000)
    try home.file("c/b/f", bytes: 100_000)
    let found = RuleEvaluator().evaluate(
      rule(["~/c/*"], granularity: .each, catchAll: true), in: context(home))
    try withExtendedLifetime(home) {
      #expect(found.count == 2)
      #expect(found[0].id == "t.rule:\(home.url.path)/c/a")
      #expect(found[0].title == "Test — a")
      #expect(found.allSatisfy { $0.source == .catchAllRule })
    }
  }

  @Test func minAgeFilters() throws {
    let home = try TempHome()
    try home.file("c/new/f", bytes: 100_000)
    try home.file("c/old/f", bytes: 100_000)
    try age(home.url.appendingPathComponent("c/new"), days: 10)
    try age(home.url.appendingPathComponent("c/old"), days: 40)
    let found = RuleEvaluator().evaluate(
      rule(["~/c/*"], granularity: .each, minAgeDays: 30), in: context(home))
    withExtendedLifetime(home) {
      #expect(found.map(\.title) == ["Test — old"])
    }
  }

  @Test func minSizeFilters() throws {
    let home = try TempHome()
    try home.file("c/big/f", bytes: 2_000_000)
    try home.file("c/small/f", bytes: 1000)
    let found = RuleEvaluator().evaluate(
      rule(["~/c/*"], granularity: .each, minSizeMB: 1), in: context(home))
    withExtendedLifetime(home) {
      #expect(found.map(\.title) == ["Test — big"])
    }
  }

  @Test func excludeAppleDropsAppleFolders() throws {
    let home = try TempHome()
    try home.file("c/com.apple.x/f", bytes: 100_000)
    try home.file("c/group.com.apple.y/f", bytes: 100_000)
    try home.file("c/org.other/f", bytes: 100_000)
    let found = RuleEvaluator().evaluate(
      rule(["~/c/*"], granularity: .each, excludeApple: true), in: context(home))
    withExtendedLifetime(home) {
      #expect(found.map(\.title) == ["Test — org.other"])
    }
  }

  @Test func excludeAppleDropsUnprefixedAppleCaches() throws {
    let home = try TempHome()
    for name in ["CloudKit", "geoservices", "FamilyCircle", "GameKit", "PassKit", "org.other"] {
      try home.file("c/\(name)/f", bytes: 100_000)
    }
    let found = RuleEvaluator().evaluate(
      rule(["~/c/*"], granularity: .each, excludeApple: true), in: context(home))
    withExtendedLifetime(home) {
      #expect(found.map(\.title) == ["Test — org.other"])
    }
  }

  @Test func ownerAppRunningBecomesKeepPerMatch() throws {
    let home = try TempHome()
    try home.file("c/com.run.app/f", bytes: 100_000)
    try home.file("c/com.idle.app/f", bytes: 100_000)
    let found = RuleEvaluator().evaluate(
      rule(["~/c/*"], granularity: .each, inUse: InUseSpec(ownerAppRunning: true)),
      in: context(home, running: ["com.run.app"]))
    withExtendedLifetime(home) {
      #expect(found.count == 2)
      let idle = found.first { $0.title.hasSuffix("com.idle.app") }
      let busy = found.first { $0.title.hasSuffix("com.run.app") }
      #expect(idle?.safety == .safe)
      #expect(busy?.safety == .keep)
      #expect(busy?.keepReason == "com.run.app is running")
    }
  }

  @Test func emptyMatchProducesNothing() throws {
    let home = try TempHome()
    try home.dir("c/empty")
    let ctx = context(home)
    withExtendedLifetime(home) {
      #expect(RuleEvaluator().evaluate(rule(["~/nothing/*"]), in: ctx).isEmpty)
      #expect(RuleEvaluator().evaluate(rule(["~/c/empty"]), in: ctx).isEmpty)
    }
  }
}
