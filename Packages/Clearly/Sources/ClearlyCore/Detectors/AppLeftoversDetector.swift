import ClearlySystem
import Foundation

/// Folders in ~/Library left by apps that are no longer installed.
public struct AppLeftoversDetector: Detector {
  public let id = "leftovers"
  public let area = "Leftovers"

  private static let folders = [
    "Application Support", "Caches", "Containers", "Group Containers", "HTTPStorages",
    "Preferences", "Saved Application State", "WebKit", "Logs", "Application Scripts",
  ]
  private static let suffixes = ["Preferences": ".plist", "Saved Application State": ".savedState"]

  private struct KnownApps: Decodable {
    let folders: [String: String]
    let vendors: [String: [String]]
  }

  private struct Group {
    let key: String
    var title: String
    var urls: [URL] = []
  }

  public init() {}

  public func detect(in ctx: ScanContext) async -> [Finding] {
    let known = Self.loadKnown()
    let folderMap = Dictionary(
      known.folders.map { ($0.key.lowercased(), ($0.key, $0.value)) },
      uniquingKeysWith: { a, _ in a }
    )
    let vendors = Dictionary(
      known.vendors.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { a, _ in a })
    let apps = ctx.apps.installedApps()
    let bundleIDs = apps.map { $0.bundleID.lowercased() }
    let names = Set(
      apps.flatMap { app -> [String] in
        [
          app.bundleID, (app.fileName as NSString).deletingPathExtension, app.bundleName,
          app.executable,
        ].compactMap { $0?.lowercased() }
      })

    func installed(_ name: String) -> Bool {
      let n = name.lowercased()
      return names.contains(n) || bundleIDs.contains { n.hasPrefix($0 + ".") }
    }

    var groups: [String: Group] = [:]
    let library = ctx.home.appendingPathComponent("Library")
    for folder in Self.folders {
      let entries =
        (try? FileManager.default.contentsOfDirectory(
          at: library.appendingPathComponent(folder), includingPropertiesForKeys: nil,
          options: [.skipsHiddenFiles])) ?? []
      for url in entries {
        var name = url.lastPathComponent
        if let suffix = Self.suffixes[folder], name.hasSuffix(suffix) {
          name = String(name.dropLast(suffix.count))
        }
        var key: String
        var title: String
        var isDisplay = false
        if let prefixes = vendors[name.lowercased()] {
          // Vendor folder stays while any of its apps is installed
          let inUse = prefixes.contains { p in
            bundleIDs.contains {
              p.hasSuffix(".") ? $0.hasPrefix(p.lowercased()) : $0 == p.lowercased()
            }
          }
          if inUse { continue }
          key = name
          title = Self.lastComponent(name)
        } else {
          let stripped = Self.strip(name)
          if stripped.lowercased().hasPrefix("com.apple.") { continue }
          if let (display, bundleID) = folderMap[stripped.lowercased()] {
            if installed(stripped) || installed(bundleID) { continue }
            key = bundleID
            title = display
            isDisplay = true
          } else if stripped.filter({ $0 == "." }).count >= 2 {
            if installed(stripped) { continue }
            key = stripped
            title = Self.lastComponent(stripped)
          } else {
            continue
          }
        }
        var group = groups[key.lowercased()] ?? Group(key: key, title: title)
        // Display-name folder beats the reverse-DNS fallback
        if isDisplay { group.title = title }
        group.urls.append(url)
        groups[key.lowercased()] = group
      }
    }

    return groups.values.compactMap { group -> Finding? in
      let paths = group.urls.map { ctx.measure($0) }
      guard paths.reduce(0, { $0 + $1.bytes }) > 0 else { return nil }
      return Finding(
        id: "leftovers:\(group.key)", title: String(localized: "\(group.title) (not installed)"),
        category: .leftovers, group: area, safety: .review, regrowth: .gone, action: .trash,
        explanation: String(
          localized: "Settings and data left behind by an app that is no longer installed."),
        ifDeleted: String(
          localized: "The app's old settings and data are gone. Reinstalling starts fresh."),
        paths: paths)
    }.sorted { $0.id < $1.id }
  }

  // Leading team ID and group. prefixes
  private static func strip(_ name: String) -> String {
    var n = name
    if n.count > 11, let dot = n.firstIndex(of: "."), n.distance(from: n.startIndex, to: dot) == 10,
      n[..<dot].allSatisfy({ $0.isUppercase || $0.isNumber })
    {
      n = String(n[n.index(after: dot)...])
    }
    if n.hasPrefix("group.") { n = String(n.dropFirst(6)) }
    return n
  }

  private static func lastComponent(_ name: String) -> String {
    name.split(separator: ".").last.map(String.init) ?? name
  }

  private static func loadKnown() -> KnownApps {
    guard let url = Bundle.module.url(forResource: "known-apps", withExtension: "json"),
      let data = try? Data(contentsOf: url),
      let known = try? JSONDecoder().decode(KnownApps.self, from: data)
    else { return KnownApps(folders: [:], vendors: [:]) }
    return known
  }
}
