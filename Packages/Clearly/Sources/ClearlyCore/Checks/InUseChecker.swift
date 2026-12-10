import ClearlySystem
import Foundation

public struct InUseChecker: Sendable {
  private let processes: any ProcessListing
  private let apps: any InstalledAppsProviding
  private let now: @Sendable () -> Date

  public init(
    processes: any ProcessListing, apps: any InstalledAppsProviding,
    now: @Sendable @escaping () -> Date = Date.init
  ) {
    self.processes = processes
    self.apps = apps
    self.now = now
  }

  /// Nil means free to clean.
  public func reason(for spec: InUseSpec, paths: [URL]) -> String? {
    let runningIDs = processes.runningBundleIDs()
    if let id = spec.apps.first(where: runningIDs.contains) { return runningReason(id) }
    if spec.ownerAppRunning,
      let id = paths.map(\.lastPathComponent).first(where: runningIDs.contains)
    {
      return runningReason(id)
    }
    let executables = processes.runningExecutableNames()
    if let name = spec.processes.first(where: executables.contains) {
      return "\(name) is running"
    }
    if let emulator = spec.emulator {
      let arguments = processes.arguments(ofExecutablesWithPrefix: "qemu-system")
      if let arguments {
        if arguments.contains(where: { hasPair($0, "-avd", emulator) }) {
          return "Emulator \"\(emulator)\" is running"
        }
      } else {
        return "An Android emulator is running"
      }
    }
    if let hours = spec.modifiedWithinHours {
      let cutoff = now().addingTimeInterval(-hours * 3600)
      if paths.contains(where: { Self.modifiedSince(cutoff, $0) }) {
        let text = hours == hours.rounded() ? String(Int(hours)) : String(hours)
        return "Changed in the last \(text) hours"
      }
    }
    return nil
  }

  private func runningReason(_ bundleID: String) -> String {
    let name = apps.installedApps().first { $0.bundleID == bundleID }?.bundleName
    return "\(name ?? bundleID) is running"
  }

  private func hasPair(_ args: [String], _ flag: String, _ value: String) -> Bool {
    zip(args, args.dropFirst()).contains { $0 == flag && $1 == value }
  }

  // Path plus immediate children; unreadable existing items count as modified
  static func modifiedSince(_ cutoff: Date, _ url: URL) -> Bool {
    let fm = FileManager.default
    var info = stat()
    if lstat(url.path, &info) != 0 && errno == ENOENT { return false }
    guard let attrs = try? fm.attributesOfItem(atPath: url.path),
      let own = attrs[.modificationDate] as? Date
    else { return true }
    if own > cutoff { return true }
    guard attrs[.type] as? FileAttributeType == .typeDirectory else { return false }
    guard let names = try? fm.contentsOfDirectory(atPath: url.path) else { return true }
    return names.contains { name in
      let child = url.appendingPathComponent(name).path
      guard let date = (try? fm.attributesOfItem(atPath: child))?[.modificationDate] as? Date
      else { return true }
      return date > cutoff
    }
  }
}
