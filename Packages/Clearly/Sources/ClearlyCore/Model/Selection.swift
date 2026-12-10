import Foundation

public struct Selection: Sendable, Equatable {
  public private(set) var ids: Set<String> = []

  public init() {}

  public func isSelectable(_ f: Finding) -> Bool { f.safety != .keep && !f.isInfoOnly }

  public mutating func addDefaults(for f: Finding) {
    if isSelectable(f) && f.safety == .safe { ids.insert(f.id) }
  }

  public mutating func toggle(_ f: Finding) {
    guard isSelectable(f) else { return }
    if !ids.insert(f.id).inserted { ids.remove(f.id) }
  }

  public func totalBytes(in findings: [Finding]) -> Int64 {
    findings.filter { ids.contains($0.id) }.reduce(0) { $0 + $1.bytes }
  }

  public func trashBytes(in findings: [Finding], home: URL) -> Int64 {
    findings.filter { ids.contains($0.id) }
      .flatMap { $0.trashPaths(home: home) }.reduce(0) { $0 + $1.bytes }
  }
}

extension Finding {
  // Caches are deleted, the rest goes to Trash
  public func trashPaths(home: URL) -> [MeasuredPath] {
    guard action == .trash else { return [] }
    let caches = home.appending(path: "Library/Caches").standardizedFileURL.pathComponents
    return paths.filter { !$0.url.standardizedFileURL.pathComponents.starts(with: caches) }
  }
}
