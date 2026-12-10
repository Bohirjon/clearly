import Foundation

public enum ScanEvent: Sendable {
  case finding(Finding)
  case progress(completed: Int, total: Int, area: String)
  case finished
}

/// Runs rules and detectors in precedence phases; each path is claimed once.
public struct Scanner: Sendable {
  let catalog: RuleCatalog
  let detectors: [any Detector]
  let context: ScanContext

  public init(catalog: RuleCatalog, detectors: [any Detector], context: ScanContext) {
    self.catalog = catalog
    self.detectors = detectors
    self.context = context
  }

  public static func live(home: URL) throws -> Scanner {
    Scanner(catalog: try .bundled(), detectors: Detectors.all(), context: .live(home: home))
  }

  public func scan() -> AsyncStream<ScanEvent> {
    AsyncStream { continuation in
      let task = Task {
        await run(continuation)
        continuation.yield(.finished)
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  private struct Unit: Sendable {
    let phase: Int
    let area: String
    let run: @Sendable (ScanContext) async -> [Finding]
  }

  // Specific rules, then detectors, then catch-all rules
  private var units: [Unit] {
    func rule(_ r: Rule) -> Unit {
      Unit(phase: r.catchAll ? 2 : 0, area: r.group) { RuleEvaluator().evaluate(r, in: $0) }
    }
    return catalog.rules.filter { !$0.catchAll }.map(rule)
      + detectors.map { d in Unit(phase: 1, area: d.area) { await d.detect(in: $0) } }
      + catalog.rules.filter(\.catchAll).map(rule)
  }

  private func run(_ out: AsyncStream<ScanEvent>.Continuation) async {
    let units = self.units
    let context = self.context
    var pending = Set(units.indices)
    var claimed: [[String]] = []
    for phase in 0...2 {
      var buffered: [Finding] = []
      await withTaskGroup(of: (Int, [Finding]).self) { group in
        for i in units.indices where units[i].phase == phase {
          let unit = units[i]
          group.addTask { (i, await unit.run(context)) }
        }
        for await (i, found) in group {
          pending.remove(i)
          if phase == 0 {
            buffered += found
          } else {
            for f in found { if let f = Self.admit(f, &claimed) { out.yield(.finding(f)) } }
          }
          let area = pending.min().map { units[$0].area } ?? units[i].area
          out.yield(
            .progress(completed: units.count - pending.count, total: units.count, area: area))
        }
      }
      if Task.isCancelled { return }
      // Longer paths first, so the most specific rule claims
      let sorted = buffered.sorted { (Self.depth($0), $1.id) > (Self.depth($1), $0.id) }
      for f in sorted { if let f = Self.admit(f, &claimed) { out.yield(.finding(f)) } }
    }
  }

  // Drops paths overlapping a claim, then claims the rest
  // ponytail: linear scan over claims; use a trie if path counts grow large
  static func admit(_ finding: Finding, _ claimed: inout [[String]]) -> Finding? {
    var f = finding
    f.paths.removeAll { p in
      let c = components(p.url)
      return claimed.contains { c.starts(with: $0) || $0.starts(with: c) }
    }
    if f.paths.isEmpty && f.action != .command && !f.isInfoOnly { return nil }
    claimed += f.paths.map { components($0.url) }
    return f
  }

  private static func components(_ url: URL) -> [String] {
    url.standardizedFileURL.pathComponents
  }

  private static func depth(_ f: Finding) -> Int {
    f.paths.map { components($0.url).count }.max() ?? 0
  }
}
