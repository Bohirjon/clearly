import Foundation

public struct MeasuredPath: Hashable, Sendable {
  public let url: URL
  public let bytes: Int64
  public let partial: Bool

  public init(url: URL, bytes: Int64, partial: Bool) {
    self.url = url
    self.bytes = bytes
    self.partial = partial
  }
}

public enum FindingSource: Equatable, Sendable { case rule, catchAllRule, detector }

public struct Finding: Identifiable, Sendable {
  public let id: String
  public let title: String
  public let category: Category
  public let group: String
  public var safety: Safety
  public let regrowth: Regrowth
  public let action: ActionKind
  public let commands: [CleanCommand]
  public let explanation: String
  public let ifDeleted: String
  public var paths: [MeasuredPath]
  public let commandBytes: Int64
  public var keepReason: String?
  public let inUse: InUseSpec
  public let deleteContentsOnly: Bool
  public let source: FindingSource
  public let isInfoOnly: Bool

  public var bytes: Int64 { paths.reduce(commandBytes) { $0 + $1.bytes } }
  public var partiallyMeasured: Bool { paths.contains { $0.partial } }

  public init(
    id: String, title: String, category: Category, group: String, safety: Safety,
    regrowth: Regrowth, action: ActionKind, commands: [CleanCommand] = [], explanation: String,
    ifDeleted: String, paths: [MeasuredPath], commandBytes: Int64 = 0, keepReason: String? = nil,
    inUse: InUseSpec = InUseSpec(), deleteContentsOnly: Bool = false,
    source: FindingSource = .detector, isInfoOnly: Bool = false
  ) {
    self.id = id
    self.title = title
    self.category = category
    self.group = group
    self.safety = safety
    self.regrowth = regrowth
    self.action = action
    self.commands = commands
    self.explanation = explanation
    self.ifDeleted = ifDeleted
    self.paths = paths
    self.commandBytes = commandBytes
    self.keepReason = keepReason
    self.inUse = inUse
    self.deleteContentsOnly = deleteContentsOnly
    self.source = source
    self.isInfoOnly = isInfoOnly
  }
}
