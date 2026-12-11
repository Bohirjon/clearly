import ClearlySystem
import ClearlyTestSupport
import Foundation
import Testing
import os

@testable import ClearlyCore

/// Sleeps, then returns canned findings; records cancellation.
private struct SlowDetector: Detector {
  let id = "slow"
  let area = "Slow"
  var delay: Duration = .milliseconds(300)
  var findings: [Finding] = []
  let started = OSAllocatedUnfairLock(initialState: false)
  let sawCancel = OSAllocatedUnfairLock<Bool?>(initialState: nil)

  func detect(in ctx: ScanContext) async -> [Finding] {
    started.withLock { $0 = true }
    try? await Task.sleep(for: delay)
    sawCancel.withLock { $0 = Task.isCancelled }
    return findings
  }
}

struct ScannerTests {
  private func context(_ home: TempHome, now: Date = Date()) -> ScanContext {
    ScanContext(
      home: home.url, processes: FakeProcessList(), apps: FakeInstalledApps(),
      queries: FakeQueryRunner(), now: now)
  }

  // Leftovers skip folders changed in the last 7 days
  private let later = Date().addingTimeInterval(30 * 86400)

  private func rule(
    _ id: String, _ paths: [String], each: Bool = false, minAgeDays: Int = 0,
    catchAll: Bool = false
  ) -> Rule {
    Rule(
      id: id, title: id, category: .caches, group: id, paths: paths,
      granularity: each ? .each : .whole, safety: .review, regrowth: .regenerates,
      action: .delete, explanation: "e", ifDeleted: "i", minAgeDays: minAgeDays,
      catchAll: catchAll)
  }

  // Same paths and flags as the bundled rules, without size floors
  private var chrome: Rule { rule("browsers.chrome", ["~/Library/Caches/Google/Chrome"]) }
  private var jetbrains: Rule {
    rule(
      "jetbrains.caches",
      ["~/Library/Caches/JetBrains/*/caches", "~/Library/Caches/JetBrains/*/index"])
  }
  private var otherCaches: Rule {
    rule("caches.other-apps", ["~/Library/Caches/*"], each: true, catchAll: true)
  }

  private func scanner(
    _ home: TempHome, _ rules: [Rule], _ detectors: [any Detector] = [], now: Date = Date()
  ) throws -> ClearlyCore.Scanner {
    let data = try JSONEncoder().encode(RuleFile(schemaVersion: 1, rules: rules))
    return ClearlyCore.Scanner(
      catalog: try RuleCatalog(files: [("t.json", data)]), detectors: detectors,
      context: context(home, now: now))
  }

  private func events(_ s: ClearlyCore.Scanner) async -> [ScanEvent] {
    var out: [ScanEvent] = []
    for await e in s.scan() { out.append(e) }
    return out
  }

  private func findings(_ events: [ScanEvent]) -> [Finding] {
    events.compactMap { if case .finding(let f) = $0 { f } else { nil } }
  }

  private func names(_ found: [Finding], _ idPrefix: String) -> Set<String> {
    Set(
      found.filter { $0.id.hasPrefix(idPrefix) }.flatMap(\.paths).map(\.url.lastPathComponent))
  }

  private func fake(_ url: URL, info: Bool = false, action: ActionKind = .trash) -> Finding {
    Finding(
      id: "fake:\(url.lastPathComponent)", title: "Fake", category: .leftovers, group: "Fake",
      safety: .review, regrowth: .gone, action: action, explanation: "e", ifDeleted: "i",
      paths: [MeasuredPath(url: url, bytes: 100, partial: false)], isInfoOnly: info)
  }

  @Test func cancelledConsumerEndsStreamWithoutFindings() async throws {
    let home = try TempHome()
    for i in 0..<50 { try home.file("Library/Caches/Google/Chrome/f\(i)", bytes: 10_000) }
    let s = try scanner(home, [chrome])
    let task = Task {
      while !Task.isCancelled { await Task.yield() }
      return await events(s)
    }
    task.cancel()
    let found = findings(await task.value)
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func uncancelledScanStillFinishes() async throws {
    let home = try TempHome()
    try home.file("Library/Caches/Google/Chrome/f", bytes: 10_000)
    let all = await events(try scanner(home, [chrome]))
    withExtendedLifetime(home) {
      #expect(findings(all).count == 1)
      if case .finished = all.last {} else { Issue.record("no .finished") }
    }
  }

  @Test func specificRuleBeatsCatchAll() async throws {
    let home = try TempHome()
    try home.file("Library/Caches/JetBrains/IntelliJIdea2024.1/caches/f", bytes: 1000)
    let found = findings(await events(try scanner(home, [otherCaches, jetbrains])))
    withExtendedLifetime(home) {
      #expect(found.contains { $0.id == "jetbrains.caches" })
      #expect(!names(found, "caches.other-apps").contains("JetBrains"))
    }
  }

  @Test func catchAllNeverOffersJetBrainsLocalHistory() async throws {
    let home = try TempHome()
    try home.file("Library/Caches/JetBrains/Rider2026.3/LocalHistory/f", bytes: 60_000_000)
    let scanner = ClearlyCore.Scanner(
      catalog: try .bundled(), detectors: [], context: context(home))
    let found = findings(await events(scanner))
    withExtendedLifetime(home) {
      #expect(!found.flatMap(\.paths).contains { $0.url.path.contains("JetBrains") })
    }
  }

  @Test func dotCacheLeavesHuggingFaceToken() async throws {
    let home = try TempHome()
    try home.file(".cache/huggingface/token", bytes: 100)
    try home.file(".cache/huggingface/hub/x", bytes: 1000)
    let scanner = ClearlyCore.Scanner(
      catalog: try .bundled(), detectors: [], context: context(home))
    let found = findings(await events(scanner))
    withExtendedLifetime(home) {
      // The hub has its own rule; the token and the catch-all stay out
      #expect(!found.flatMap(\.paths).contains { $0.url.lastPathComponent == "token" })
      #expect(names(found, "caches.dot-cache").isEmpty)
    }
  }

  @Test func dotCacheCatchAllYieldsToUv() async throws {
    let home = try TempHome()
    try home.file(".cache/uv/a", bytes: 1000)
    try home.file(".cache/tool/a", bytes: 1000)
    let uv = rule("python.uv", ["~/.cache/uv"])
    let dot = rule("caches.dot-cache", ["~/.cache/*"], each: true, catchAll: true)
    let found = findings(await events(try scanner(home, [dot, uv])))
    withExtendedLifetime(home) {
      #expect(names(found, "python.uv") == ["uv"])
      #expect(names(found, "caches.dot-cache") == ["tool"])
    }
  }

  @Test func catchAllSkipsWhatSpecificRulesCover() async throws {
    let home = try TempHome()
    try home.file("Library/Caches/Google/Other/f", bytes: 1000)
    try home.file("Library/Caches/jetbrains/Rider/LocalHistory/f", bytes: 1000)
    try home.file("Library/Caches/Googler/f", bytes: 1000)
    let found = findings(await events(try scanner(home, [otherCaches, chrome, jetbrains])))
    withExtendedLifetime(home) {
      #expect(names(found, "caches.other-apps") == ["Googler"])
    }
  }

  @Test func nestedOuterPathDropped() async throws {
    let home = try TempHome()
    try home.file("Library/Caches/Google/Chrome/f", bytes: 1000)
    try home.file("Library/Caches/Googler/f", bytes: 1000)
    let found = findings(await events(try scanner(home, [otherCaches, chrome])))
    withExtendedLifetime(home) {
      #expect(found.contains { $0.id == "browsers.chrome" })
      // Component match, not string prefix
      #expect(names(found, "caches.other-apps") == ["Googler"])
    }
  }

  @Test func detectorBeatsCatchAll() async throws {
    let home = try TempHome()
    try home.file("Library/Caches/com.kagi.kagimacOS/f", bytes: 1000)
    let found = findings(
      await events(try scanner(home, [otherCaches], [AppLeftoversDetector()], now: later)))
    withExtendedLifetime(home) {
      #expect(names(found, "leftovers:") == ["com.kagi.kagimacOS"])
      #expect(names(found, "caches.other-apps").isEmpty)
    }
  }

  @Test func installersBeatOldDownloads() async throws {
    let home = try TempHome()
    let old = Date().addingTimeInterval(-100 * 86400)
    try home.file("Downloads/setup.dmg", bytes: 1000, modified: old)
    try home.file("Downloads/movie.mov", bytes: 1000, modified: old)
    let installers = rule(
      "downloads.old-installers", ["~/Downloads/*.dmg"], each: true, minAgeDays: 30)
    let downloads = rule(
      "downloads.old-downloads", ["~/Downloads/*"], each: true, minAgeDays: 90, catchAll: true)
    let found = findings(await events(try scanner(home, [downloads, installers])))
    withExtendedLifetime(home) {
      #expect(names(found, "downloads.old-installers") == ["setup.dmg"])
      #expect(names(found, "downloads.old-downloads") == ["movie.mov"])
    }
  }

  @Test func longerSpecificRuleWins() async throws {
    let home = try TempHome()
    try home.file("c/inner/f", bytes: 1000)
    try home.file("c/g", bytes: 1000)
    // Slow inner rule, so outer finishes first
    for i in 0..<500 { try home.file("d/x/\(i)", bytes: 10) }
    let rules = [rule("outer", ["~/c"]), rule("inner", ["~/c/inner", "~/d/x"])]
    let found = findings(await events(try scanner(home, rules)))
    withExtendedLifetime(home) {
      #expect(found.map(\.id) == ["inner"])
    }
  }

  @Test func deeperPathBeatsShallowPathOfMultiPathRule() async throws {
    let home = try TempHome()
    try home.file("a/b/c/d/f", bytes: 1000)
    try home.file("x/y/z/f", bytes: 1000)
    let rules = [rule("wide", ["~/a/b/c/d", "~/x"]), rule("narrow", ["~/x/y/z"])]
    let found = findings(await events(try scanner(home, rules)))
    let paths = Dictionary(
      found.map { ($0.id, $0.paths.map(\.url.lastPathComponent)) }, uniquingKeysWith: +)
    withExtendedLifetime(home) {
      #expect(paths == ["wide": ["d"], "narrow": ["z"]])
    }
  }

  @Test func deeperDetectorPathWinsWhateverFinishesFirst() async throws {
    let home = try TempHome()
    let outer = home.url.appendingPathComponent("Library/Application Support/JetBrains")
    let inner = outer.appendingPathComponent("IntelliJIdea2024.1")
    let detectors: [any Detector] = [
      SlowDetector(delay: .zero, findings: [fake(outer)]),
      SlowDetector(delay: .milliseconds(200), findings: [fake(inner)]),
    ]
    let found = findings(await events(try scanner(home, [], detectors)))
    #expect(found.map(\.id) == ["fake:IntelliJIdea2024.1"])
  }

  @Test func overlapIsByPathComponent() {
    func f(_ path: String) -> Finding { fake(URL(fileURLWithPath: path)) }
    var claimed = [URL(fileURLWithPath: "/a/b").pathComponents]
    #expect(ClearlyCore.Scanner.admit([f("/a/bc")], &claimed).count == 1)
    #expect(ClearlyCore.Scanner.admit([f("/a/b/c")], &claimed).isEmpty)
    #expect(ClearlyCore.Scanner.admit([f("/a")], &claimed).isEmpty)
    #expect(ClearlyCore.Scanner.admit([f("/a/b/")], &claimed).isEmpty)
  }

  @Test func totalsDoNotDoubleCount() async throws {
    let home = try TempHome()
    let files = [
      try home.file("Library/Caches/Google/Chrome/f", bytes: 1000),
      try home.file("Library/Caches/JetBrains/IntelliJIdea2024.1/caches/f", bytes: 1000),
      try home.file("Library/Caches/com.kagi.kagimacOS/f", bytes: 1000),
      try home.file("Library/Caches/com.foo.app/f", bytes: 1000),
    ]
    let found = findings(
      await events(
        try scanner(
          home, [otherCaches, chrome, jetbrains], [AppLeftoversDetector()], now: later)))
    let paths = found.flatMap(\.paths).map(\.url.standardizedFileURL.pathComponents)
    withExtendedLifetime(home) {
      // Each file sits under exactly one offered path
      for file in files {
        let c = file.standardizedFileURL.pathComponents
        #expect(paths.filter { c.starts(with: $0) }.count == 1, "\(file.path)")
      }
      for (i, a) in paths.enumerated() {
        for b in paths[(i + 1)...] { #expect(!a.starts(with: b) && !b.starts(with: a)) }
      }
    }
  }

  @Test func noCatchAllBeforeDetectorsFinish() async throws {
    let home = try TempHome()
    let slowDir = try home.dir("Library/Caches/com.slow.thing")
    try home.file("Library/Caches/com.slow.thing/f", bytes: 1000)
    try home.file("Library/Caches/com.other.thing/f", bytes: 1000)
    let detector = SlowDetector(findings: [fake(slowDir)])
    let all = await events(try scanner(home, [otherCaches], [detector]))
    let ids = findings(all).map(\.id)
    withExtendedLifetime(home) {
      #expect(ids.first == "fake:com.slow.thing")
      #expect(ids.dropFirst().allSatisfy { $0.hasPrefix("caches.other-apps") })
      #expect(!names(findings(all), "caches.other-apps").contains("com.slow.thing"))
    }
  }

  @Test func keepsCommandAndInfoFindingsWithoutPaths() async throws {
    let home = try TempHome()
    let dir = try home.dir("c/x")
    try home.file("c/x/f", bytes: 1000)
    let detector = SlowDetector(
      delay: .zero,
      findings: [fake(dir, info: true), fake(dir, action: .command), fake(dir)])
    let found = findings(await events(try scanner(home, [rule("x", ["~/c/x"])], [detector])))
    withExtendedLifetime(home) {
      #expect(found.map(\.id) == ["x", "fake:x", "fake:x"])
      #expect(found.dropFirst().allSatisfy { $0.paths.isEmpty })
    }
  }

  @Test func emitsFinishedLast() async throws {
    let home = try TempHome()
    try home.file("Library/Caches/Google/Chrome/f", bytes: 1000)
    let all = await events(
      try scanner(home, [chrome, otherCaches], [SlowDetector(delay: .zero)]))
    let progress = all.compactMap {
      if case .progress(let done, let total, _) = $0 { (done, total) } else { nil }
    }
    #expect(progress.map(\.0) == [1, 2, 3])
    #expect(progress.allSatisfy { $0.1 == 3 })
    #expect(all.filter { if case .finished = $0 { true } else { false } }.count == 1)
    guard case .finished = all.last else {
      Issue.record("last event is not .finished")
      return
    }
  }

  @Test func cancellationStops() async throws {
    let home = try TempHome()
    try home.file("Library/Caches/com.foo.app/f", bytes: 1000)
    let detector = SlowDetector(delay: .seconds(30))
    let s = try scanner(home, [otherCaches], [detector])
    let consumer = Task {
      var got: [ScanEvent] = []
      for await e in s.scan() { got.append(e) }
      return got
    }
    for _ in 0..<100 where !detector.started.withLock({ $0 }) {
      try await Task.sleep(for: .milliseconds(20))
    }
    consumer.cancel()
    let got = await consumer.value
    for _ in 0..<100 where detector.sawCancel.withLock({ $0 }) == nil {
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(detector.sawCancel.withLock { $0 } == true)
    #expect(findings(got).isEmpty)
  }
}
