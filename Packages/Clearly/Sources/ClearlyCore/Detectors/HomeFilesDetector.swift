import Foundation

public struct ProjectKind: Decodable, Sendable {
  let id: String
  let title: String
  let markers: [String]
  let folders: [String]
  let ifDeleted: String

  private struct File: Decodable { let kinds: [ProjectKind] }

  public static func bundled() -> [ProjectKind] {
    guard let url = Bundle.module.url(forResource: "projects", withExtension: "json"),
      let data = try? Data(contentsOf: url),
      let file = try? JSONDecoder().decode(File.self, from: data)
    else { return [] }
    return file.kinds
  }

  func hasMarker(in names: Set<String>) -> Bool {
    markers.contains { marker in
      marker.hasPrefix("*.")
        ? names.contains { $0.hasSuffix(marker.dropFirst()) } : names.contains(marker)
    }
  }
}

/// Build folders of untouched projects, found by one walk of the home folder.
public struct HomeFilesDetector: Detector {
  public let id = "home-files"
  public let area = "Your files"

  private let kinds: [ProjectKind]
  private static let untouchedDays = 30.0
  private static let keys: [URLResourceKey] = [
    .isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .volumeIdentifierKey,
    .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .contentModificationDateKey,
  ]

  public init(kinds: [ProjectKind] = ProjectKind.bundled()) {
    self.kinds = kinds
  }

  struct BuildFolder {
    let url: URL
    let kindIndex: Int
  }

  public func detect(in ctx: ScanContext) async -> [Finding] {
    var builds: [BuildFolder] = []
    // Newest file date per directory, summed up per project below
    var newestByDir: [String: Date] = [:]
    let completed = Self.walk(
      ctx, kinds: kinds, onBuild: { builds.append($0) },
      onFile: { url, values in
        guard let date = values.contentModificationDate else { return }
        let dir = url.deletingLastPathComponent().path
        if date > newestByDir[dir] ?? .distantPast { newestByDir[dir] = date }
      })
    guard completed else { return [] }

    var projects: [URL: [BuildFolder]] = [:]
    for build in builds { projects[build.url.deletingLastPathComponent(), default: []] += [build] }
    let cutoff = ctx.now.addingTimeInterval(-Self.untouchedDays * 86400)
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .full

    var found: [Finding] = []
    for (project, folders) in projects {
      if Task.isCancelled { return [] }
      let prefix = project.path + "/"
      let newest = newestByDir.filter { $0.key == project.path || $0.key.hasPrefix(prefix) }
        .values.max()
      if let newest, newest > cutoff { continue }
      let kind = kinds[folders.map(\.kindIndex).min() ?? 0]
      var detail = Self.tilde(project, home: ctx.home)
      if let newest {
        detail +=
          " · "
          + String(
            localized: "Last changed \(formatter.localizedString(for: newest, relativeTo: ctx.now))"
          )
      }
      let name = project.lastPathComponent
      found.append(
        Finding(
          id: "project:\(project.path)", title: name, category: .developer,
          group: String(localized: "\(kind.title) projects"), safety: .review,
          regrowth: .regenerates, action: .delete,
          explanation: String(localized: "\(kind.title) build output for \(name)."),
          ifDeleted: kind.ifDeleted,
          paths: folders.map(\.url).sorted { $0.path < $1.path }.map { ctx.measure($0) },
          detail: detail, sortDate: newest))
    }
    return found.sorted { $0.id < $1.id }
  }

  private static func tilde(_ url: URL, home: URL) -> String {
    url.path.hasPrefix(home.path) ? "~" + url.path.dropFirst(home.path.count) : url.path
  }

  // Walks home; false when cancelled. Skips Library, Trash, hidden, symlinks, other volumes.
  static func walk(
    _ ctx: ScanContext, kinds: [ProjectKind], onBuild: (BuildFolder) -> Void,
    onFile: (URL, URLResourceValues) -> Void
  ) -> Bool {
    let home = ctx.home
    let homeVolume = try? home.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier
    var skippedAtHome: Set<String> = ["library", ".trash"]
    if !ctx.fullDiskAccess { skippedAtHome.formUnion(["desktop", "documents", "downloads"]) }
    guard
      let walker = FileManager.default.enumerator(
        at: home, includingPropertiesForKeys: keys, options: [.skipsPackageDescendants],
        errorHandler: { _, _ in true })
    else { return true }

    // Enumerator URLs come back symlink-resolved; map them under home again
    let resolved: String = {
      guard let raw = realpath(home.path, nil) else { return home.path }
      defer { free(raw) }
      return String(cString: raw)
    }()
    func reported(_ url: URL) -> URL {
      guard url.path.hasPrefix(resolved + "/") else { return url }
      return URL(fileURLWithPath: home.path + url.path.dropFirst(resolved.count))
    }

    var cancelled = false
    var done = false
    while !done && !cancelled {
      autoreleasepool {
        guard let url = walker.nextObject() as? URL else {
          done = true
          return
        }
        if Task.isCancelled {
          cancelled = true
          return
        }
        guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return }
        if values.isSymbolicLink == true { return }
        guard values.isDirectory == true else {
          onFile(reported(url), values)
          return
        }
        let name = url.lastPathComponent
        let otherVolume =
          homeVolume != nil
          && !(homeVolume as AnyObject).isEqual(values.volumeIdentifier as AnyObject)
        if otherVolume {
          walker.skipDescendants()
          return
        }
        if let index = buildKind(url, name: name, kinds: kinds) {
          onBuild(BuildFolder(url: reported(url), kindIndex: index))
          walker.skipDescendants()
          return
        }
        if name.hasPrefix(".") || (walker.level == 1 && skippedAtHome.contains(name.lowercased())) {
          walker.skipDescendants()
        }
      }
    }
    return !cancelled
  }

  // First kind whose folder name and marker both match
  private static func buildKind(_ url: URL, name: String, kinds: [ProjectKind]) -> Int? {
    let candidates = kinds.indices.filter { kinds[$0].folders.contains(name) }
    guard !candidates.isEmpty else { return nil }
    let siblings = Set(
      (try? FileManager.default.contentsOfDirectory(
        atPath: url.deletingLastPathComponent().path)) ?? [])
    return candidates.first { kinds[$0].hasMarker(in: siblings) }
  }
}
