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
    guard Self.walk(ctx, kinds: kinds, onBuild: { builds.append($0) }, onFile: { _, _ in })
    else { return [] }

    var projects: [URL: [BuildFolder]] = [:]
    for build in builds { projects[build.url.deletingLastPathComponent(), default: []] += [build] }
    let cutoff = ctx.now.addingTimeInterval(-Self.untouchedDays * 86400)
    let skip = Set(builds.map(\.url.path))
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .full

    var found: [Finding] = []
    for (project, folders) in projects {
      if Task.isCancelled { return [] }
      let newest = Self.newestChange(in: project, ctx: ctx, skip: skip, recentAfter: cutoff)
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

  // Enumerator URLs come back symlink-resolved; map them under the given root again
  private static func rebased(_ url: URL, root: URL) -> URL {
    let resolved = realpath(root.path, nil).map { String(cString: $0) } ?? root.path
    guard url.path.hasPrefix(resolved + "/") else { return url }
    return URL(fileURLWithPath: root.path + url.path.dropFirst(resolved.count))
  }

  // Walks home; false when cancelled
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

    while let found = walker.nextObject() as? URL {
      if Task.isCancelled { return false }
      let url = rebased(found, root: home)
      guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
      if values.isSymbolicLink == true { continue }
      guard values.isDirectory == true else {
        onFile(url, values)
        continue
      }
      let name = url.lastPathComponent
      if let index = buildKind(url, name: name, kinds: kinds) {
        onBuild(BuildFolder(url: url, kindIndex: index))
        walker.skipDescendants()
        continue
      }
      let otherVolume =
        homeVolume != nil
        && !(homeVolume as AnyObject).isEqual(values.volumeIdentifier as AnyObject)
      if name.hasPrefix(".") || otherVolume
        || (walker.level == 1 && skippedAtHome.contains(name.lowercased()))
      {
        walker.skipDescendants()
      }
    }
    return true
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

  // Newest file date outside build folders and hidden folders; stops early past recentAfter
  private static func newestChange(
    in project: URL, ctx: ScanContext, skip: Set<String>, recentAfter: Date
  ) -> Date? {
    let volume = try? project.resourceValues(forKeys: [.volumeIdentifierKey]).volumeIdentifier
    guard
      let walker = FileManager.default.enumerator(
        at: project, includingPropertiesForKeys: keys, options: [.skipsPackageDescendants],
        errorHandler: { _, _ in true })
    else { return nil }
    var newest: Date?
    while let found = walker.nextObject() as? URL {
      if Task.isCancelled { return nil }
      let url = rebased(found, root: project)
      guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
      if values.isSymbolicLink == true { continue }
      if values.isDirectory == true {
        let otherVolume =
          volume != nil && !(volume as AnyObject).isEqual(values.volumeIdentifier as AnyObject)
        if url.lastPathComponent.hasPrefix(".") || skip.contains(url.path) || otherVolume {
          walker.skipDescendants()
        }
        continue
      }
      if let date = values.contentModificationDate, date > newest ?? .distantPast {
        newest = date
        if date > recentAfter { return date }
      }
    }
    return newest
  }
}
