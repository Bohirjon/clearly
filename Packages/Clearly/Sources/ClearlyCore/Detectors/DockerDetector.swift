import ClearlySystem
import Foundation

/// Reclaimable Docker images and build cache.
public struct DockerDetector: Detector {
  public let id = "docker"
  public let area = "Docker"

  public init() {}

  public func detect(in ctx: ScanContext) async -> [Finding] {
    let result: CommandResult
    do { result = try await ctx.queries.run(.dockerSystemDF) } catch CommandError.timedOut {
      return [notRunning()]
    } catch { return [] }
    guard result.exitCode == 0 else { return [notRunning()] }
    var total: Int64 = 0
    for line in result.stdout.split(whereSeparator: \.isNewline) {
      guard let row = try? JSONDecoder().decode([String: String].self, from: Data(line.utf8)),
        let type = row["Type"], type == "Images" || type == "Build Cache"
      else { continue }
      total += Self.bytes(row["Reclaimable"] ?? "")
    }
    guard total > 0 else { return [] }
    return [
      Finding(
        id: "docker:prune", title: String(localized: "Unused Docker images and build cache"),
        category: .developer, group: area, safety: .review, regrowth: .redownloads,
        action: .command, commands: [.dockerPruneImages, .dockerPruneBuildCache],
        explanation: String(localized: "Docker images and build cache that no container uses."),
        ifDeleted: String(localized: "Docker downloads or rebuilds them when needed."),
        paths: [], commandBytes: total)
    ]
  }

  private func notRunning() -> Finding {
    Finding(
      id: "docker:not-running", title: String(localized: "Docker isn’t running"),
      category: .developer, group: area, safety: .review, regrowth: .redownloads,
      action: .command, explanation: String(localized: "Open Docker to measure its disk use."),
      ifDeleted: "", paths: [], isInfoOnly: true)
  }

  // "977.6MB (41%)" -> bytes; decimal units, unparsable is 0
  static func bytes(_ text: String) -> Int64 {
    let token = text.split(separator: " ").first.map(String.init) ?? ""
    let units: [(String, Double)] = [
      ("TB", 1e12), ("GB", 1e9), ("MB", 1e6), ("kB", 1e3), ("B", 1),
    ]
    for (suffix, factor) in units where token.hasSuffix(suffix) {
      guard let n = Double(token.dropLast(suffix.count)), n >= 0 else { return 0 }
      return Int64(n * factor)
    }
    return 0
  }
}
