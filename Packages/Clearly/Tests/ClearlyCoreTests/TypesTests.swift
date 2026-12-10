import Foundation
import Testing

@testable import ClearlyCore

private let specJSON = """
  {
    "id": "xcode.xctestdevices",
    "title": "Xcode test simulator copies",
    "category": "developer",
    "group": "Xcode",
    "paths": ["~/Library/Developer/XCTestDevices"],
    "granularity": "whole",
    "safety": "safe",
    "regrowth": "regenerates",
    "action": "delete",
    "explanation": "Copies of simulators.",
    "ifDeleted": "Xcode makes fresh copies.",
    "deleteContentsOnly": true,
    "minAgeDays": 0,
    "minSizeMB": 1,
    "excludeApple": false,
    "inUse": { "apps": [], "processes": [], "modifiedWithinHours": null, "ownerAppRunning": true }
  }
  """

@Test func decodesSpecExample() throws {
  let rule = try JSONDecoder().decode(Rule.self, from: Data(specJSON.utf8))
  #expect(rule.id == "xcode.xctestdevices")
  #expect(rule.deleteContentsOnly)
  #expect(rule.granularity == .whole)
  #expect(rule.minSizeMB == 1)
  #expect(!rule.excludeApple)
  #expect(rule.inUse.ownerAppRunning)
}

@Test func decodesMinimalRuleWithDefaults() throws {
  let json = """
    {"id":"a","title":"A","category":"caches","group":"G","paths":["~/x"],
     "safety":"review","regrowth":"gone","action":"trash","explanation":"e","ifDeleted":"d"}
    """
  let rule = try JSONDecoder().decode(Rule.self, from: Data(json.utf8))
  #expect(rule.granularity == .whole)
  #expect(!rule.deleteContentsOnly)
  #expect(rule.minAgeDays == 0)
  #expect(!rule.catchAll)
  #expect(rule.references.isEmpty)
  #expect(rule.inUse == InUseSpec())
}

@Test func emulatorIsNotAJSONKey() throws {
  let data = try JSONEncoder().encode(InUseSpec(emulator: "x"))
  #expect(!String(decoding: data, as: UTF8.self).contains("emulator"))
}

@Test func regrowthLabels() {
  #expect(Regrowth.regenerates.label == "Comes back on its own")
  #expect(Regrowth.redownloads.label == "Downloads again when needed")
  #expect(Regrowth.gone.label == "Gone for good")
}

@Test func findingBytesSumsPaths() {
  let finding = Finding(
    id: "f", title: "F", category: .caches, group: "G", safety: .safe, regrowth: .gone,
    action: .delete, explanation: "e", ifDeleted: "d",
    paths: [
      MeasuredPath(url: URL(fileURLWithPath: "/a"), bytes: 10, partial: false),
      MeasuredPath(url: URL(fileURLWithPath: "/b"), bytes: 20, partial: true),
    ], commandBytes: 5)
  #expect(finding.bytes == 35)
  #expect(finding.partiallyMeasured)
}

@Test func bigFilesCategoryIsLast() {
  #expect(Category.allCases.last == .bigFiles)
  #expect(Category.bigFiles.title == "Big files")
}

@Test func displayOrderPutsOldestFirstThenLargest() {
  func f(_ id: String, _ bytes: Int64, _ date: Date?) -> Finding {
    Finding(
      id: id, title: id, category: .bigFiles, group: "g", safety: .review,
      regrowth: .gone, action: .trash, explanation: "", ifDeleted: "",
      paths: [MeasuredPath(url: URL(filePath: "/x/\(id)"), bytes: bytes, partial: false)],
      sortDate: date)
  }
  let old = Date(timeIntervalSince1970: 0)
  let new = Date(timeIntervalSince1970: 1000)
  let order = [f("a", 5, new), f("b", 1, .distantPast), f("c", 9, nil), f("d", 7, old)]
    .displayOrder().map(\.id)
  #expect(order == ["b", "d", "a", "c"])
}
