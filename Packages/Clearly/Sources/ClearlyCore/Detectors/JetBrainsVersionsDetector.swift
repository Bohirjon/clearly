import ClearlySystem
import Foundation

/// Old JetBrains IDE settings folders.
public struct JetBrainsVersionsDetector: Detector {
  public let id = "jetbrains-versions"
  public let area = "JetBrains"

  // Folder product to app-name key
  private static let aliases = [
    "ideaic": "intellijidea", "ideaiu": "intellijidea", "pycharmce": "pycharm",
  ]

  public init() {}

  public func detect(in ctx: ScanContext) async -> [Finding] {
    let root = ctx.home.appendingPathComponent("Library/Application Support/JetBrains")
    let pattern = /^([A-Za-z]+)(\d{4})\.(\d+)$/
    var byProduct: [String: [(url: URL, version: [Int])]] = [:]
    for url in AndroidImagesDetector.subdirs(root) {
      guard let m = url.lastPathComponent.wholeMatch(of: pattern),
        let year = Int(m.2), let minor = Int(m.3)
      else { continue }
      byProduct[String(m.1), default: []].append((url, [year, minor]))
    }
    let names = ctx.apps.installedApps().flatMap { app in
      [app.bundleName, app.fileName].compactMap { $0 }.map(Self.normalize)
    }
    var found: [Finding] = []
    for (product, folders) in byProduct {
      let key = Self.normalize(product)
      let appKey = Self.aliases[key] ?? key
      let installed = names.contains { $0.hasPrefix(appKey) }
      let newest = folders.map(\.version).max { $0.lexicographicallyPrecedes($1) }
      let recent = ctx.now.addingTimeInterval(-30 * 86_400)
      for folder in folders where folder.version != newest || !installed {
        // Newest of a "missing" product may be a Toolbox install
        if !installed, folder.version == newest,
          let date = try? folder.url.resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate, date > recent
        {
          continue
        }
        let name = folder.url.lastPathComponent
        let version = folder.version.map(String.init).joined(separator: ".")
        found.append(
          Finding(
            id: "jetbrains:\(name)", title: String(localized: "\(product) \(version) settings"),
            category: .developer, group: area, safety: .review, regrowth: .gone, action: .delete,
            explanation: installed
              ? String(localized: "Settings from an older version of \(product).")
              : String(localized: "Settings left by \(product), which isn't installed."),
            ifDeleted: String(
              localized: "Plugins and settings saved for \(product) \(version) are gone."),
            paths: [ctx.measure(folder.url)]))
      }
    }
    return found.sorted { $0.id < $1.id }
  }

  // Lowercase, no spaces or .app
  private static func normalize(_ name: String) -> String {
    name.lowercased().replacingOccurrences(of: " ", with: "")
  }
}
