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
  package let lastOpened: any LastOpenedProviding
  package let bigFileMinBytes: Int64
  package let fullDiskAccess: Bool

  public init(
    home: URL, processes: any ProcessListing, apps: any InstalledAppsProviding,
    queries: any QueryRunning, now: Date,
    lastOpened: any LastOpenedProviding = NoLastOpened(),
    bigFileMinBytes: Int64 = 600 * 1_048_576, fullDiskAccess: Bool = true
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
    self.lastOpened = lastOpened
    self.bigFileMinBytes = bigFileMinBytes
    self.fullDiskAccess = fullDiskAccess
  }

  public static func live(home: URL, bigFileMinBytes: Int64 = 600 * 1_048_576) -> ScanContext {
    ScanContext(
      home: home, processes: SystemProcessList(),
      apps: SystemInstalledApps(roots: [
        URL(fileURLWithPath: "/Applications"),
        home.appendingPathComponent("Applications"),
      ]),
      queries: QueryRunner(), now: Date(),
      lastOpened: SpotlightLastOpened(), bigFileMinBytes: bigFileMinBytes,
      fullDiskAccess: FullDiskAccess.isGranted(home: home))
  }

  func measure(_ url: URL) -> MeasuredPath {
    let m = sizes.measure(url)
    return MeasuredPath(url: url, bytes: m.bytes, partial: m.partial)
  }
}
