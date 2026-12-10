import Foundation

public enum RuleProblem: Equatable, Sendable {
  case malformed(String)
  case unsupportedSchema(Int)
  case unknownKey(String)
  case duplicateID
  case pathNotInHome(String)
  case dotDot(String)
  case commandInData
  case trashMustBeGone
  case emptyText(String)
  case safeWithoutReferences
}

public struct RuleIssue: Equatable, Sendable {
  public let file: String
  public let ruleID: String?
  public let problem: RuleProblem

  public var isWarning: Bool { problem == .safeWithoutReferences }
}

public enum RuleCatalogError: Error, Equatable { case invalid([RuleIssue]) }

public struct RuleCatalog: Sendable {
  public let rules: [Rule]
  public static let schemaVersion = 1

  public init(files: [(name: String, data: Data)]) throws(RuleCatalogError) {
    let found = Self.issues(in: files)
    if found.contains(where: { !$0.isWarning }) { throw .invalid(found) }
    rules = files.flatMap { (try? JSONDecoder().decode(RuleFile.self, from: $0.data).rules) ?? [] }
  }

  public static func bundled() throws(RuleCatalogError) -> RuleCatalog {
    try RuleCatalog(files: bundledFiles())
  }

  // Rules/ is copied as a folder so other json resources are not loaded
  package static func bundledFiles() -> [(name: String, data: Data)] {
    let urls = Bundle.module.urls(forResourcesWithExtension: "json", subdirectory: "Rules") ?? []
    return urls.sorted { $0.lastPathComponent < $1.lastPathComponent }
      .compactMap { url in
        (try? Data(contentsOf: url)).map { (name: url.lastPathComponent, data: $0) }
      }
  }

  public static func issues(in files: [(name: String, data: Data)]) -> [RuleIssue] {
    var out: [RuleIssue] = []
    var seen = Set<String>()
    for (name, data) in files {
      func add(_ id: String?, _ problem: RuleProblem) {
        out.append(RuleIssue(file: name, ruleID: id, problem: problem))
      }
      guard let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
        add(nil, .malformed("not a JSON object"))
        continue
      }
      for key in top.keys.sorted() where !["schemaVersion", "rules"].contains(key) {
        add(nil, .unknownKey(key))
      }
      if let version = top["schemaVersion"] as? Int, version != schemaVersion {
        add(nil, .unsupportedSchema(version))
        continue
      }
      // Unknown keys per rule, from the raw JSON
      for raw in top["rules"] as? [[String: Any]] ?? [] {
        let id = raw["id"] as? String
        for key in raw.keys.sorted() where !Rule.allowedKeys.contains(key) {
          add(id, .unknownKey(key))
        }
        let inUse = raw["inUse"] as? [String: Any] ?? [:]
        for key in inUse.keys.sorted() where !InUseSpec.allowedKeys.contains(key) {
          add(id, .unknownKey(key))
        }
      }
      let decoded: RuleFile
      do {
        decoded = try JSONDecoder().decode(RuleFile.self, from: data)
      } catch {
        add(nil, .malformed(String(describing: error)))
        continue
      }
      for rule in decoded.rules {
        if !seen.insert(rule.id).inserted { add(rule.id, .duplicateID) }
        for path in rule.paths {
          if !path.hasPrefix("~/") { add(rule.id, .pathNotInHome(path)) }
          if path.split(separator: "/").contains("..") { add(rule.id, .dotDot(path)) }
        }
        if rule.action == .command { add(rule.id, .commandInData) }
        if rule.action == .trash && rule.regrowth != .gone { add(rule.id, .trashMustBeGone) }
        for (field, text) in [
          ("title", rule.title), ("explanation", rule.explanation), ("ifDeleted", rule.ifDeleted),
        ] where text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          add(rule.id, .emptyText(field))
        }
        if rule.safety == .safe && rule.references.isEmpty { add(rule.id, .safeWithoutReferences) }
      }
    }
    return out
  }
}

extension Rule {
  public var localizedTitle: String { localized("title", title) }
  public var localizedExplanation: String { localized("explanation", explanation) }
  public var localizedIfDeleted: String { localized("ifDeleted", ifDeleted) }

  // Catalog lookup, JSON text as fallback
  private func localized(_ field: String, _ fallback: String) -> String {
    Bundle.module.localizedString(forKey: "\(id).\(field)", value: fallback, table: "Rules")
  }
}
