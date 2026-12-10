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
  private static let suffixes = [
    "Preferences": ".plist", "Saved Application State": ".savedState",
    "HTTPStorages": ".binarycookies",
  ]
  // Folders where plain files are expected
  private static let fileFolders: Set<String> = ["Preferences", "HTTPStorages"]

  struct KnownApps: Decodable {
    let folders: [String: String]
    let vendors: [String: [String]]
    let appleSkipPrefixes: [String]
    let keepPrefixes: [String]
    // Apple caches without a com.apple. prefix
    let appleCacheNames: [String]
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
    let allIDs = apps.flatMap { [$0.bundleID] + $0.embeddedBundleIDs }
    let bundleIDs = allIDs.map { $0.lowercased() }
    let names = Set(
      apps.flatMap { app -> [String] in
        [
          app.bundleID, (app.fileName as NSString).deletingPathExtension, app.bundleName,
          app.executable,
        ].compactMap { $0?.lowercased() }
      }
    ).union(bundleIDs)

    // Vendor and product of each non-Apple app
    let vendorPairs = Set(
      apps.filter { !$0.isApple }.flatMap { [$0.bundleID] + $0.embeddedBundleIDs }.map(
        Self.firstTwo))

    func installed(_ name: String) -> Bool {
      let n = name.lowercased()
      return names.contains(n) || bundleIDs.contains { n.hasPrefix($0 + ".") }
        || (n.filter { $0 == "." }.count >= 2 && vendorPairs.contains(Self.firstTwo(n)))
    }

    var groups: [String: Group] = [:]
    let library = ctx.home.appendingPathComponent("Library")
    for folder in Self.folders {
      let entries =
        (try? FileManager.default.contentsOfDirectory(
          at: library.appendingPathComponent(folder), includingPropertiesForKeys: nil,
          options: [.skipsHiddenFiles])) ?? []
      for url in entries {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        let isDir = values?.isDirectory == true || values?.isSymbolicLink == true
        let isKnownFile =
          Self.fileFolders.contains(folder)
          && url.lastPathComponent.hasSuffix(Self.suffixes[folder] ?? "")
        if !isDir && !isKnownFile { continue }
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
              let p = p.lowercased()
              return p.hasSuffix(".") ? $0.hasPrefix(p) : ($0 == p || $0.hasPrefix(p + "."))
            }
          }
          if inUse { continue }
          key = name
          title = Self.lastComponent(name)
        } else {
          let stripped = Self.strip(name)
          let lower = stripped.lowercased()
          if Self.isApple(name.lowercased()) || Self.isApple(lower)
            || known.appleSkipPrefixes.contains(where: { lower.hasPrefix($0) })
            || known.keepPrefixes.contains(where: {
              lower.hasPrefix($0) || ("group." + lower).hasPrefix($0)
            })
          {
            continue
          }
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

    // An uninstalled app doesn't write; unreadable counts as recent
    let cutoff = ctx.now.addingTimeInterval(-7 * 86400)
    return groups.values.compactMap { group -> Finding? in
      if group.urls.contains(where: { InUseChecker.modifiedSince(cutoff, $0) }) { return nil }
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

  // Team IDs and group prefixes, in any order
  private static func strip(_ name: String) -> String {
    var n = name
    while true {
      if n.hasPrefix("group.") {
        n.removeFirst(6)
      } else if n.hasPrefix("groups.") {
        n.removeFirst(7)
      } else if n.count > 11, n[n.index(n.startIndex, offsetBy: 10)] == ".",
        n.prefix(10).allSatisfy({ ($0.isASCII && $0.isUppercase) || $0.isNumber })
      {
        n.removeFirst(11)
      } else {
        return n
      }
    }
  }

  // com.apple. at a component boundary
  private static func isApple(_ lower: String) -> Bool {
    lower.hasPrefix("com.apple.") || lower.contains(".com.apple.")
  }

  private static func firstTwo(_ id: String) -> String {
    id.lowercased().split(separator: ".").prefix(2).joined(separator: ".")
  }

  private static func lastComponent(_ name: String) -> String {
    name.split(separator: ".").last.map(String.init) ?? name
  }

  static func loadKnown() -> KnownApps {
    guard let url = Bundle.module.url(forResource: "known-apps", withExtension: "json"),
      let data = try? Data(contentsOf: url),
      let known = try? JSONDecoder().decode(KnownApps.self, from: data)
    else {
      return KnownApps(
        folders: [:], vendors: [:], appleSkipPrefixes: [], keepPrefixes: [], appleCacheNames: [])
    }
    return KnownApps(
      folders: known.folders, vendors: known.vendors,
      appleSkipPrefixes: known.appleSkipPrefixes.map { $0.lowercased() },
      keepPrefixes: known.keepPrefixes.map { $0.lowercased() },
      appleCacheNames: known.appleCacheNames.map { $0.lowercased() })
  }
}
