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

  public static func live(home: URL, bigFileMinBytes: Int64 = 600 * 1_048_576) throws -> Scanner {
    Scanner(
      catalog: try .bundled(), detectors: Detectors.all(),
      context: .live(home: home, bigFileMinBytes: bigFileMinBytes))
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
    // Catch-alls never take what a specific rule covers, found or not
    let reserved = catalog.rules.filter { !$0.catchAll }.flatMap(\.paths)
    func unreserved(_ found: [Finding]) -> [Finding] {
      found.map { f in
        var f = f
        f.paths.removeAll { p in reserved.contains { context.expander.overlaps($0, p.url) } }
        return f
      }
    }
    for phase in 0...2 {
      var buffered: [Finding] = []
      await withTaskGroup(of: (Int, [Finding]).self) { group in
        for i in units.indices where units[i].phase == phase {
          let unit = units[i]
          group.addTask { Task.isCancelled ? (i, []) : (i, await unit.run(context)) }
        }
        for await (i, found) in group {
          pending.remove(i)
          // Rules and detectors wait for their phase; catch-alls stream
          if phase < 2 {
            buffered += found
          } else {
            for f in Self.admit(unreserved(found), &claimed) { out.yield(.finding(f)) }
          }
          let area = pending.min().map { units[$0].area } ?? units[i].area
          out.yield(
            .progress(completed: units.count - pending.count, total: units.count, area: area))
        }
      }
      if Task.isCancelled { return }
      for f in Self.admit(buffered, &claimed) { out.yield(.finding(f)) }
    }
  }

  // Claims paths deepest first; drops findings left empty
  // ponytail: linear scan over claims; use a trie if path counts grow large
  static func admit(_ findings: [Finding], _ claimed: inout [[String]]) -> [Finding] {
    let comps = findings.map { $0.paths.map { components($0.url) } }
    let pairs = comps.indices.flatMap { i in comps[i].indices.map { (i, $0) } }
      .sorted { a, b in
        (comps[a.0][a.1].count, findings[b.0].id, b.1)
          > (comps[b.0][b.1].count, findings[a.0].id, a.1)
      }
    var kept = comps.map { Array(repeating: false, count: $0.count) }
    for (i, j) in pairs {
      let c = comps[i][j]
      if claimed.contains(where: { c.starts(with: $0) || $0.starts(with: c) }) { continue }
      claimed.append(c)
      kept[i][j] = true
    }
    return findings.indices.compactMap { i in
      var f = findings[i]
      f.paths = f.paths.indices.filter { kept[i][$0] }.map { f.paths[$0] }
      return f.paths.isEmpty && f.action != .command && !f.isInfoOnly ? nil : f
    }.sorted { (depth($0), $1.id) > (depth($1), $0.id) }
  }

  private static func components(_ url: URL) -> [String] {
    url.standardizedFileURL.pathComponents
  }

  private static func depth(_ f: Finding) -> Int {
    f.paths.map { components($0.url).count }.max() ?? 0
  }
}
