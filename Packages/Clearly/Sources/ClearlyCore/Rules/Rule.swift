import Foundation

public struct Rule: Codable, Identifiable, Sendable {
  public let id: String
  public let title: String
  public let category: Category
  public let group: String
  public let paths: [String]
  public var granularity: Granularity = .whole
  public let safety: Safety
  public let regrowth: Regrowth
  public let action: ActionKind
  public let explanation: String
  public let ifDeleted: String
  public var deleteContentsOnly = false
  public var minAgeDays = 0
  public var minSizeMB = 0
  public var excludeApple = false
  public var catchAll = false
  public var references: [String] = []
  public var inUse = InUseSpec()

  public static let allowedKeys: Set<String> = [
    "id", "title", "category", "group", "paths", "granularity", "safety", "regrowth", "action",
    "explanation", "ifDeleted", "deleteContentsOnly", "minAgeDays", "minSizeMB", "excludeApple",
    "catchAll", "references", "inUse",
  ]

  public init(
    id: String, title: String, category: Category, group: String, paths: [String],
    granularity: Granularity = .whole, safety: Safety, regrowth: Regrowth, action: ActionKind,
    explanation: String, ifDeleted: String, deleteContentsOnly: Bool = false,
    minAgeDays: Int = 0, minSizeMB: Int = 0, excludeApple: Bool = false, catchAll: Bool = false,
    references: [String] = [], inUse: InUseSpec = InUseSpec()
  ) {
    self.id = id
    self.title = title
    self.category = category
    self.group = group
    self.paths = paths
    self.granularity = granularity
    self.safety = safety
    self.regrowth = regrowth
    self.action = action
    self.explanation = explanation
    self.ifDeleted = ifDeleted
    self.deleteContentsOnly = deleteContentsOnly
    self.minAgeDays = minAgeDays
    self.minSizeMB = minSizeMB
    self.excludeApple = excludeApple
    self.catchAll = catchAll
    self.references = references
    self.inUse = inUse
  }

  private enum CodingKeys: String, CodingKey {
    case id, title, category, group, paths, granularity, safety, regrowth, action, explanation
    case ifDeleted, deleteContentsOnly, minAgeDays, minSizeMB, excludeApple, catchAll
    case references, inUse
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    title = try c.decode(String.self, forKey: .title)
    category = try c.decode(Category.self, forKey: .category)
    group = try c.decode(String.self, forKey: .group)
    paths = try c.decode([String].self, forKey: .paths)
    granularity = try c.decodeIfPresent(Granularity.self, forKey: .granularity) ?? .whole
    safety = try c.decode(Safety.self, forKey: .safety)
    regrowth = try c.decode(Regrowth.self, forKey: .regrowth)
    action = try c.decode(ActionKind.self, forKey: .action)
    explanation = try c.decode(String.self, forKey: .explanation)
    ifDeleted = try c.decode(String.self, forKey: .ifDeleted)
    deleteContentsOnly = try c.decodeIfPresent(Bool.self, forKey: .deleteContentsOnly) ?? false
    minAgeDays = try c.decodeIfPresent(Int.self, forKey: .minAgeDays) ?? 0
    minSizeMB = try c.decodeIfPresent(Int.self, forKey: .minSizeMB) ?? 0
    excludeApple = try c.decodeIfPresent(Bool.self, forKey: .excludeApple) ?? false
    catchAll = try c.decodeIfPresent(Bool.self, forKey: .catchAll) ?? false
    references = try c.decodeIfPresent([String].self, forKey: .references) ?? []
    inUse = try c.decodeIfPresent(InUseSpec.self, forKey: .inUse) ?? InUseSpec()
  }
}

public struct RuleFile: Codable, Sendable {
  public let schemaVersion: Int
  public let rules: [Rule]

  public init(schemaVersion: Int, rules: [Rule]) {
    self.schemaVersion = schemaVersion
    self.rules = rules
  }
}
