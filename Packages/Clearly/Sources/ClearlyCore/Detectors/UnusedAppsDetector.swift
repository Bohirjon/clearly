import ClearlySystem
import Foundation

/// Apps not opened for a long time.
public struct UnusedAppsDetector: Detector {
  public let id = "unused-apps"
  public let area = "Apps"
  private let thresholdDays: Int

  public init(thresholdDays: Int = 180) { self.thresholdDays = thresholdDays }

  public func detect(in ctx: ScanContext) async -> [Finding] {
    let cutoff = ctx.now.addingTimeInterval(-Double(thresholdDays) * 86_400)
    let running = ctx.processes.runningBundleIDs()
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .full
    return ctx.apps.installedApps().compactMap { app -> Finding? in
      guard !app.isApple, app.ownedByCurrentUser else { return nil }
      if let used = app.lastUsed, used >= cutoff { return nil }
      let name = ((app.bundleName ?? app.fileName) as NSString).deletingPathExtension
      let isRunning = running.contains(app.bundleID)
      return Finding(
        id: "unused:\(app.bundleID)", title: name, category: .apps, group: area,
        safety: isRunning ? .keep : .review, regrowth: .gone, action: .trash,
        explanation: app.lastUsed.map {
          String(
            localized: "Last opened \(formatter.localizedString(for: $0, relativeTo: ctx.now))")
        } ?? String(localized: "Never opened"),
        ifDeleted: String(
          localized: "\(name) goes to the Trash. You can reinstall it from its website."),
        paths: [ctx.measure(app.url)],
        keepReason: isRunning ? String(localized: "\(name) is running") : nil)
    }.sorted { $0.id < $1.id }
  }
}
