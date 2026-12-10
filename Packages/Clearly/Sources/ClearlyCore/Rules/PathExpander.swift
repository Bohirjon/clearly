import Foundation

/// Expands rule paths (`~`, `*`) to existing paths; read-only.
public struct PathExpander: Sendable {
  let home: URL

  public init(home: URL) { self.home = home }

  public func expand(_ pattern: String) -> [URL] {
    var parts = pattern.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    // Fail closed on dot components
    if parts.contains(where: { $0 == "." || $0 == ".." }) { return [] }
    var current: [URL]
    if parts.first == "~" {
      parts.removeFirst()
      current = [home]
    } else {
      current = [URL(fileURLWithPath: "/")]
    }
    for part in parts {
      var next: [URL] = []
      for base in current {
        // Never descend through a symlinked dir
        guard isRealDirectory(base) else { continue }
        if part.contains("*") {
          let names = (try? FileManager.default.contentsOfDirectory(atPath: base.path)) ?? []
          for name in names where matches(part, name) {
            next.append(base.appendingPathComponent(name))
          }
        } else {
          next.append(base.appendingPathComponent(part))
        }
      }
      current = next
    }
    return
      current
      .filter { (try? $0.checkResourceIsReachable()) != nil || isSymlink($0) }
      .sorted { $0.path < $1.path }
  }

  private func matches(_ pattern: String, _ name: String) -> Bool {
    if name.hasPrefix(".") && !pattern.hasPrefix(".") { return false }
    // Only `*` is a wildcard
    var escaped = ""
    for ch in pattern {
      if "[]?\\".contains(ch) { escaped.append("\\") }
      escaped.append(ch)
    }
    return fnmatch(escaped, name, 0) == 0
  }

  private func isSymlink(_ url: URL) -> Bool {
    (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
  }

  private func isRealDirectory(_ url: URL) -> Bool {
    guard let v = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey]) else {
      return false
    }
    return v.isSymbolicLink != true && v.isDirectory == true
  }
}
