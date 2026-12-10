import Foundation

/// Turns one rule into findings.
struct RuleEvaluator {
  func evaluate(_ rule: Rule, in ctx: ScanContext) -> [Finding] {
    var seen = Set<URL>()
    var matches = rule.paths.flatMap { ctx.expander.expand($0) }.filter { seen.insert($0).inserted }
    if rule.excludeApple {
      let appleNames = Set(AppLeftoversDetector.loadKnown().appleCacheNames)
      matches.removeAll {
        let name = $0.lastPathComponent.lowercased()
        return name.hasPrefix("com.apple.") || name.hasPrefix("group.com.apple.")
          || appleNames.contains(name)
      }
    }
    if rule.minAgeDays > 0 {
      let cutoff = ctx.now.addingTimeInterval(-Double(rule.minAgeDays) * 86400)
      matches = matches.filter { (modified($0).map { $0 <= cutoff }) ?? false }
    }
    var measured: [MeasuredPath] = []
    for url in matches {
      if Task.isCancelled { return [] }
      measured.append(ctx.measure(url))
    }
    switch rule.granularity {
    case .whole:
      return finding(rule, id: rule.id, title: rule.localizedTitle, paths: measured, ctx)
        .map { [$0] } ?? []
    case .each:
      let minBytes = Int64(rule.minSizeMB) * 1_048_576
      return measured.filter { $0.bytes >= minBytes }.compactMap {
        finding(
          rule, id: "\(rule.id):\($0.url.path)",
          title: "\(rule.localizedTitle) — \($0.url.lastPathComponent)", paths: [$0], ctx)
      }
    }
  }

  private func finding(
    _ rule: Rule, id: String, title: String, paths: [MeasuredPath], _ ctx: ScanContext
  ) -> Finding? {
    guard !paths.isEmpty, paths.contains(where: { $0.bytes > 0 }) else { return nil }
    let reason = ctx.inUse.reason(for: rule.inUse, paths: paths.map(\.url))
    return Finding(
      id: id, title: title, category: rule.category, group: rule.group,
      safety: reason == nil ? rule.safety : .keep, regrowth: rule.regrowth, action: rule.action,
      explanation: rule.localizedExplanation, ifDeleted: rule.localizedIfDeleted, paths: paths,
      keepReason: reason, inUse: rule.inUse, deleteContentsOnly: rule.deleteContentsOnly,
      source: rule.catchAll ? .catchAllRule : .rule)
  }

  // lstat: never follows symlinks
  private func modified(_ url: URL) -> Date? {
    var info = stat()
    guard lstat(url.path, &info) == 0 else { return nil }
    return Date(
      timeIntervalSince1970: Double(info.st_mtimespec.tv_sec)
        + Double(info.st_mtimespec.tv_nsec) / 1e9)
  }
}
