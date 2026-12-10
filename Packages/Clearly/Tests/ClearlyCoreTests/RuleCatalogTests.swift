import ClearlyTestSupport
import Foundation
import Testing

@testable import ClearlyCore

private func rule(
  id: String = "a.b", path: String = "~/x", safety: String = "review", regrowth: String = "gone",
  action: String = "delete", explanation: String = "What it is.", extra: String = ""
) -> String {
  """
  {"id":"\(id)","title":"T","category":"developer","group":"G","paths":["\(path)"],
   "safety":"\(safety)","regrowth":"\(regrowth)","action":"\(action)",
   "explanation":"\(explanation)","ifDeleted":"Nothing bad."\(extra)}
  """
}

private func file(_ rules: String..., version: Int = 1, extra: String = "") -> Data {
  Data(
    "{\"schemaVersion\":\(version),\(extra)\"rules\":[\(rules.joined(separator: ","))]}".utf8)
}

private func problems(_ files: [(name: String, data: Data)]) -> [RuleProblem] {
  RuleCatalog.issues(in: files).map(\.problem)
}

private func problems(_ data: Data) -> [RuleProblem] { problems([("t.json", data)]) }

@Suite struct RuleCatalogTests {
  @Test func bundledRulesHaveNoErrors() throws {
    let files = RuleCatalog.bundledFiles()
    #expect(RuleCatalog.issues(in: files).filter { !$0.isWarning }.isEmpty)
    #expect(
      Set(files.map(\.name)) == [
        "developer.json", "caches.json", "downloads.json", "toolchains.json", "apps.json",
      ])
    #expect(try RuleCatalog.bundled().rules.count >= 16)
  }

  @Test func rejectsUnknownKey() {
    let data = file(rule(extra: ",\"explaination\":\"x\""))
    #expect(problems(data).contains(.unknownKey("explaination")))
  }

  @Test func rejectsUnknownKeyInInUseAndTopLevel() {
    let data = file(rule(extra: ",\"inUse\":{\"app\":[]}"), extra: "\"extra\":1,")
    let found = problems(data)
    #expect(found.contains(.unknownKey("app")))
    #expect(found.contains(.unknownKey("extra")))
  }

  @Test func rejectsUnknownSchema() {
    #expect(problems(file(rule(), version: 2)) == [.unsupportedSchema(2)])
  }

  @Test func rejectsMalformedJSON() {
    let found = problems(Data("{nope".utf8))
    #expect(found.count == 1)
    guard case .malformed = found[0] else {
      Issue.record("expected malformed")
      return
    }
  }

  @Test func rejectsDuplicateIDAcrossFiles() {
    let found = problems([("a.json", file(rule())), ("b.json", file(rule()))])
    #expect(found == [.duplicateID])
  }

  @Test func rejectsPathWithoutTilde() {
    #expect(problems(file(rule(path: "/tmp/x"))) == [.pathNotInHome("/tmp/x")])
  }

  @Test func rejectsDotDot() {
    #expect(problems(file(rule(path: "~/a/../b"))) == [.dotDot("~/a/../b")])
  }

  @Test func rejectsCommandInData() {
    #expect(problems(file(rule(action: "command"))) == [.commandInData])
  }

  @Test func rejectsTrashThatRegenerates() {
    #expect(problems(file(rule(regrowth: "regenerates", action: "trash"))) == [.trashMustBeGone])
  }

  @Test func rejectsEmptyExplanation() {
    #expect(problems(file(rule(explanation: "  "))) == [.emptyText("explanation")])
  }

  @Test func warnsSafeWithoutReferences() throws {
    let data = file(rule(safety: "safe", regrowth: "regenerates"))
    let issues = RuleCatalog.issues(in: [("t.json", data)])
    #expect(issues.count == 1)
    #expect(issues[0].problem == .safeWithoutReferences)
    #expect(issues[0].isWarning)
    #expect(issues[0].file == "t.json")
    #expect(issues[0].ruleID == "a.b")
    _ = try RuleCatalog(files: [("t.json", data)])
  }

  @Test func initThrowsOnError() {
    #expect(throws: RuleCatalogError.self) {
      try RuleCatalog(files: [("t.json", file(rule(path: "/tmp/x")))])
    }
  }

  @Test func collectsAllIssuesNotJustFirst() {
    let data = file(rule(path: "~/../x", action: "command", explanation: "", extra: ",\"oops\":1"))
    #expect(problems(data).count == 4)
  }

  @Test func localizedTextFallsBackToJSON() throws {
    let rule = try #require(RuleCatalog.bundled().rules.first { $0.id == "npm.cache" })
    #expect(rule.localizedTitle == rule.title)
    #expect(rule.localizedExplanation == rule.explanation)
    #expect(rule.localizedIfDeleted == rule.ifDeleted)
  }

  @Test func allowedKeysMatchCodingKeys() throws {
    let rule = Rule(
      id: "a.b", title: "T", category: .caches, group: "G", paths: ["~/x"], safety: .safe,
      regrowth: .gone, action: .delete, explanation: "e", ifDeleted: "i",
      inUse: InUseSpec(apps: ["a"], processes: ["p"], modifiedWithinHours: 1, ownerAppRunning: true)
    )
    let json = try #require(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(rule)) as? [String: Any])
    #expect(Set(json.keys) == Rule.allowedKeys)
    let inUse = try #require(json["inUse"] as? [String: Any])
    #expect(Set(inUse.keys) == InUseSpec.allowedKeys)
  }

  @Test func bundledFilesComeOnlyFromRulesFolder() throws {
    let url = try #require(Bundle.module.resourceURL)
    // Rules/ stays a real folder in the bundle
    let inFolder = try FileManager.default.contentsOfDirectory(
      atPath: url.appendingPathComponent("Rules").path)
    #expect(
      Set(RuleCatalog.bundledFiles().map(\.name)) == Set(inFolder.filter { $0.hasSuffix(".json") }))
    #expect(!RuleCatalog.bundledFiles().isEmpty)
  }

  // Neither tool downloads its browsers back on its own
  @Test func testBrowsersAreReviewAndNameTheReinstall() throws {
    let rule = try #require(
      RuleCatalog.bundled().rules.first { $0.id == "browsers.puppeteer-playwright" })
    #expect(rule.safety == .review)
    #expect(rule.ifDeleted.contains("npx playwright install"))
    #expect(rule.ifDeleted.contains("npx puppeteer browsers install"))
  }

  @Test func jetBrainsRuleNeverReachesLocalHistory() throws {
    let rule = try #require(RuleCatalog.bundled().rules.first { $0.id == "jetbrains.caches" })
    let home = try TempHome()
    try withExtendedLifetime(home) {
      for d in ["caches", "index", "LocalHistory"] {
        try home.dir("Library/Caches/JetBrains/Rider2026.3/\(d)")
      }
      let expander = PathExpander(home: home.url)
      let hits = rule.paths.flatMap { expander.expand($0) }.map(\.lastPathComponent)
      #expect(Set(hits) == ["caches", "index"])
    }
  }

  @Test func everyNewRuleHasReferences() throws {
    let files = RuleCatalog.bundledFiles()
    #expect(RuleCatalog.issues(in: files).filter { !$0.isWarning }.isEmpty)
    for name in ["toolchains.json", "apps.json"] {
      guard let f = files.first(where: { $0.name == name }) else {
        #expect(name == "apps.json", "missing \(name)")
        continue
      }
      let rules = try RuleCatalog(files: [f]).rules
      #expect(!rules.isEmpty)
      for r in rules { #expect(!r.references.isEmpty, "\(r.id) has no references") }
    }
  }

  @Test func dotCacheCatchAllIsBundled() throws {
    let r = try #require(RuleCatalog.bundled().rules.first { $0.id == "caches.dot-cache" })
    #expect(r.paths == ["~/.cache/*"] && r.catchAll && r.granularity == .each)
    #expect(
      r.minSizeMB == 50 && r.safety == .review && r.regrowth == .redownloads
        && !r.references.isEmpty)
  }
}
