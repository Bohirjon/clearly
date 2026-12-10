import ClearlySystem
import Foundation

/// The one place real adapters are assembled for a scan.
public struct ScanContext: Sendable {
  package let home: URL
  let expander: PathExpander
  let sizes: SizeCalculator
  let inUse: InUseChecker
  package let processes: any ProcessListing
  package let apps: any InstalledAppsProviding
  let queries: any QueryRunning
  let now: Date

  public init(
    home: URL, processes: any ProcessListing, apps: any InstalledAppsProviding,
    queries: any QueryRunning, now: Date
  ) {
    self.home = home
    self.expander = PathExpander(home: home)
    self.sizes = SizeCalculator()
    // One clock per scan
    self.inUse = InUseChecker(processes: processes, apps: apps, now: { now })
    self.processes = processes
    self.apps = apps
    self.queries = queries
    self.now = now
  }

  public static func live(home: URL) -> ScanContext {
    ScanContext(
      home: home, processes: SystemProcessList(),
      apps: SystemInstalledApps(roots: [
        URL(fileURLWithPath: "/Applications"),
        home.appendingPathComponent("Applications"),
      ]),
      queries: QueryRunner(), now: Date())
  }

  func measure(_ url: URL) -> MeasuredPath {
    let m = sizes.measure(url)
    return MeasuredPath(url: url, bytes: m.bytes, partial: m.partial)
  }
}
