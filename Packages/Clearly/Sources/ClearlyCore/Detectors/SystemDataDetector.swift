import ClearlySystem
import Foundation

/// Explains System Data macOS manages itself.
public struct SystemDataDetector: Detector {
  public let id = "system-data"
  public let area = "System Data"

  public init() {}

  public func detect(in ctx: ScanContext) async -> [Finding] {
    var found: [Finding] = []
    if let result = try? await ctx.queries.run(.tmutilListSnapshots), result.exitCode == 0 {
      let count = result.stdout.split(whereSeparator: \.isNewline)
        .filter { $0.contains("com.apple.TimeMachine") }.count
      if count > 0 {
        found.append(
          info(
            "system-data:snapshots", String(localized: "Local Time Machine snapshots"),
            String(localized: "macOS removes these automatically when space runs low."), [],
            String(localized: "\(count) on this Mac.")))
      }
    }
    let swap = ctx.measure(URL(fileURLWithPath: "/private/var/vm"))
    if swap.bytes > 0 {
      found.append(
        info(
          "system-data:swap", String(localized: "Swap files"),
          String(localized: "Memory macOS moved to disk. They shrink after a restart."), [swap],
          ""))
    }
    return found
  }

  private func info(
    _ id: String, _ title: String, _ explanation: String, _ paths: [MeasuredPath],
    _ ifDeleted: String
  ) -> Finding {
    Finding(
      id: id, title: title, category: .system, group: area, safety: .keep, regrowth: .regenerates,
      action: .delete, explanation: explanation, ifDeleted: ifDeleted, paths: paths,
      isInfoOnly: true)
  }
}
