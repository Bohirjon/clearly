import Foundation

public enum Safety: String, Codable, Sendable { case safe, review, keep }

public enum Regrowth: String, Codable, Sendable {
  case regenerates, redownloads, gone

  public var label: String {
    switch self {
    case .regenerates: String(localized: "Comes back on its own")
    case .redownloads: String(localized: "Downloads again when needed")
    case .gone: String(localized: "Gone for good")
    }
  }
}

public enum ActionKind: String, Codable, Sendable { case delete, trash, command }

public enum Category: String, Codable, CaseIterable, Sendable {
  case developer, caches, apps, leftovers, downloads, system, bigFiles

  public var title: String {
    switch self {
    case .developer: String(localized: "Developer tools")
    case .caches: String(localized: "Caches")
    case .apps: String(localized: "Apps you don't use")
    case .leftovers: String(localized: "Leftovers from deleted apps")
    case .downloads: String(localized: "Downloads & installers")
    case .system: String(localized: "What's in \"System Data\"")
    case .bigFiles: String(localized: "Big files")
    }
  }
}

public enum Granularity: String, Codable, Sendable { case whole, each }

public enum CleanCommand: String, Codable, Sendable {
  case simctlDeleteUnavailable, dockerPruneImages, dockerPruneBuildCache
}

public struct InUseSpec: Codable, Equatable, Sendable {
  public var apps: [String] = []
  public var processes: [String] = []
  public var modifiedWithinHours: Double? = nil
  public var ownerAppRunning = false
  public var emulator: String? = nil

  public static let allowedKeys: Set<String> = [
    "apps", "processes", "modifiedWithinHours", "ownerAppRunning",
  ]

  // emulator is detector-only, not a JSON key
  private enum CodingKeys: String, CodingKey {
    case apps, processes, modifiedWithinHours, ownerAppRunning
  }

  public init(
    apps: [String] = [], processes: [String] = [], modifiedWithinHours: Double? = nil,
    ownerAppRunning: Bool = false, emulator: String? = nil
  ) {
    self.apps = apps
    self.processes = processes
    self.modifiedWithinHours = modifiedWithinHours
    self.ownerAppRunning = ownerAppRunning
    self.emulator = emulator
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    apps = try c.decodeIfPresent([String].self, forKey: .apps) ?? []
    processes = try c.decodeIfPresent([String].self, forKey: .processes) ?? []
    modifiedWithinHours = try c.decodeIfPresent(Double.self, forKey: .modifiedWithinHours)
    ownerAppRunning = try c.decodeIfPresent(Bool.self, forKey: .ownerAppRunning) ?? false
  }
}
