import CoreServices
import Foundation

public struct InstalledApp: Sendable, Hashable {
  public let url: URL
  public let bundleID: String
  public let fileName: String
  public let bundleName: String?
  public let executable: String?
  public let lastUsed: Date?
  public let ownedByCurrentUser: Bool
  public let isApple: Bool
  public let embeddedBundleIDs: [String]

  public init(
    url: URL, bundleID: String, fileName: String, bundleName: String? = nil,
    executable: String? = nil, lastUsed: Date? = nil, ownedByCurrentUser: Bool = true,
    isApple: Bool = false, embeddedBundleIDs: [String] = []
  ) {
    self.url = url
    self.bundleID = bundleID
    self.fileName = fileName
    self.bundleName = bundleName
    self.executable = executable
    self.lastUsed = lastUsed
    self.ownedByCurrentUser = ownedByCurrentUser
    self.isApple = isApple
    self.embeddedBundleIDs = embeddedBundleIDs
  }
}

public protocol InstalledAppsProviding: Sendable {
  func installedApps() -> [InstalledApp]
}

public struct SystemInstalledApps: InstalledAppsProviding {
  private let roots: [URL]

  public init(roots: [URL]) { self.roots = roots }

  public func installedApps() -> [InstalledApp] {
    var apps: [InstalledApp] = []
    for root in roots {
      for entry in Self.children(root) {
        if entry.pathExtension == "app" {
          apps.extend(Self.app(at: entry))
        } else {
          // One subfolder level
          for inner in Self.children(entry) where inner.pathExtension == "app" {
            apps.extend(Self.app(at: inner))
          }
        }
      }
    }
    return apps
  }

  private static func children(_ url: URL) -> [URL] {
    (try? FileManager.default.contentsOfDirectory(
      at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
  }

  // Bundles one level inside the app, links not followed
  private static func embeddedIDs(in app: URL) -> [String] {
    ["Contents/XPCServices", "Contents/PlugIns", "Contents/Library/LoginItems", "Contents/Helpers"]
      .flatMap { children(app.appendingPathComponent($0)) }
      .filter { (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true }
      .compactMap {
        let info = NSDictionary(contentsOf: $0.appendingPathComponent("Contents/Info.plist"))
        return (info as? [String: Any])?["CFBundleIdentifier"] as? String
      }
  }

  // Spotlight wins, else later file date
  static func lastUsed(spotlight: Date?, accessed: Date?, modified: Date?) -> Date? {
    spotlight ?? [accessed, modified].compactMap { $0 }.max()
  }

  private static func app(at url: URL) -> InstalledApp? {
    let plistURL = url.appendingPathComponent("Contents/Info.plist")
    guard let info = NSDictionary(contentsOf: plistURL) as? [String: Any],
      let bundleID = info["CFBundleIdentifier"] as? String
    else { return nil }
    let owner = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.ownerAccountID]
    var lastUsed: Date?
    if let item = MDItemCreateWithURL(nil, url as CFURL) {
      lastUsed = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
    let values = try? url.resourceValues(forKeys: [
      .contentAccessDateKey, .contentModificationDateKey,
    ])
    lastUsed = Self.lastUsed(
      spotlight: lastUsed, accessed: values?.contentAccessDate,
      modified: values?.contentModificationDate)
    return InstalledApp(
      url: url, bundleID: bundleID, fileName: url.lastPathComponent,
      bundleName: info["CFBundleName"] as? String,
      executable: info["CFBundleExecutable"] as? String,
      lastUsed: lastUsed,
      ownedByCurrentUser: (owner as? NSNumber)?.uint32Value == getuid(),
      isApple: bundleID.hasPrefix("com.apple."),
      embeddedBundleIDs: embeddedIDs(in: url))
  }
}

extension Array {
  fileprivate mutating func extend(_ element: Element?) {
    if let element { append(element) }
  }
}
