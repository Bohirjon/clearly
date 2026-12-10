import ClearlyCore
import Foundation

enum SafetyViolation: Error, Equatable { case outsideHome, protected, appleItem, notUserOwnedApp }

/// Spec §7 hard guards; runs before every delete or trash.
struct SafetyGuard: Sendable {
  private let home: [String]
  private let applications: [String]
  private let currentUID: uid_t
  private let protected: [[String]]

  init(
    home: URL, applications: URL = URL(filePath: "/Applications"), currentUID: uid_t = getuid()
  ) {
    let home = home.pathComponents
    self.home = home
    self.applications = applications.pathComponents
    self.currentUID = currentUID
    let names = [
      "", "Library", "Documents", "Desktop", "Downloads", "Pictures", "Movies", "Music",
      "Library/Application Support", "Library/Caches", "Library/Containers",
      "Library/Group Containers", "Library/Mobile Documents",
    ]
    protected = names.map { name in
      (home + name.split(separator: "/").map(String.init)).map { $0.lowercased() }
    }
  }

  // Checks the exact path acted on, never symlink-resolved
  func check(_ url: URL, action: ActionKind) throws(SafetyViolation) {
    let parts = url.pathComponents
    // Kernel resolves .. through links, so refuse rather than normalize
    if parts.contains(where: { $0 == "." || $0 == ".." }) { throw .protected }
    // Case-folded: APFS is usually case-insensitive
    let folded = parts.map { $0.lowercased() }
    if protected.contains(where: { $0.starts(with: folded) }) { throw .protected }
    if parts.count > home.count, parts.starts(with: home) {
      if parts.dropFirst(home.count).contains(where: isApple) { throw .appleItem }
      return
    }
    guard action == .trash, parts.count == applications.count + 1,
      parts.starts(with: applications), let name = parts.last,
      name.lowercased().hasSuffix(".app")
    else { throw .outsideHome }
    if isApple(name) { throw .appleItem }
    var info = stat()
    guard lstat(url.path, &info) == 0, info.st_uid == currentUID else { throw .notUserOwnedApp }
  }

  private func isApple(_ name: String) -> Bool {
    let lower = name.lowercased()
    return lower.hasPrefix("com.apple.") || lower.hasPrefix("group.com.apple.")
  }
}
