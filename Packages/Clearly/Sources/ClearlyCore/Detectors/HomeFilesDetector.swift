import Foundation
import UniformTypeIdentifiers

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
  private static let syncedPrefixes = ["dropbox", "google drive", "onedrive", "box"]
  private static let keys: [URLResourceKey] = [
    .isDirectoryKey, .isSymbolicLinkKey, .volumeIdentifierKey,
    .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .contentModificationDateKey,
    .isUbiquitousItemKey,
  ]

  private let minProjectBytes: Int64

  public init(kinds: [ProjectKind] = ProjectKind.bundled(), minProjectBytes: Int64 = 52_428_800) {
    self.kinds = kinds
    self.minProjectBytes = minProjectBytes
  }

  struct BuildFolder {
    let url: URL
    let kindIndex: Int
  }

  public func detect(in ctx: ScanContext) async -> [Finding] {
    var builds: [BuildFolder] = []
    // Newest file date per directory, summed up per project below
    var newestByDir: [String: Date] = [:]
    var bigFiles: [Big] = []
    let cutoff = ctx.now.addingTimeInterval(-Self.untouchedDays * 86400)
    let completed = Self.walk(
      ctx, kinds: kinds, onBuild: { builds.append($0) },
      onFile: { url, values in
        // Dotfiles (.DS_Store) are neither big files nor project activity
        if url.lastPathComponent.hasPrefix(".") { return }
        Self.noteBig(url, values, ctx, cutoff, into: &bigFiles)
        guard let date = values.contentModificationDate else { return }
        let dir = url.deletingLastPathComponent().path
        if date > newestByDir[dir] ?? .distantPast { newestByDir[dir] = date }
      })
    guard completed else { return [] }

    var projects: [URL: [BuildFolder]] = [:]
    for build in builds { projects[build.url.deletingLastPathComponent(), default: []] += [build] }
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
      let paths = folders.map(\.url).sorted { $0.path < $1.path }.map { ctx.measure($0) }
      if paths.reduce(0, { $0 + $1.bytes }) < minProjectBytes { continue }
      let title = name + " — " + paths.map(\.url.lastPathComponent).joined(separator: " + ")
      found.append(
        Finding(
          id: "project:\(project.path)", title: title, category: .developer,
          group: String(localized: "\(kind.title) projects"), safety: .review,
          regrowth: .regenerates, action: .delete,
          explanation: String(localized: "\(kind.title) build output for \(name)."),
          ifDeleted: kind.ifDeleted,
          paths: paths, detail: detail, sortDate: nil))
    }
    for file in bigFiles {
      found.append(Self.bigFinding(file, ctx: ctx, formatter: formatter))
    }
    return found.sorted { $0.id < $1.id }
  }

  static func isDataless(flags: UInt32) -> Bool { flags & 0x4000_0000 != 0 }

  private typealias Big = (
    url: URL, bytes: Int64, modified: Date?, lastOpened: Date?, synced: Bool
  )

  // Collects an old, large, local file
  private static func noteBig(
    _ url: URL, _ values: URLResourceValues, _ ctx: ScanContext, _ cutoff: Date,
    into list: inout [Big]
  ) {
    let size = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
    guard size >= ctx.bigFileMinBytes else { return }
    if let modified = values.contentModificationDate, modified > cutoff { return }
    let opened = ctx.lastOpened.lastOpened(url)
    if let opened, opened > cutoff { return }
    var info = stat()
    guard lstat(url.path, &info) == 0, !isDataless(flags: info.st_flags) else { return }
    let first = url.path.dropFirst(ctx.home.path.count + 1).split(separator: "/").first ?? ""
    let synced =
      values.isUbiquitousItem == true
      || syncedPrefixes.contains { first.lowercased().hasPrefix($0) }
    list.append((url, size, values.contentModificationDate, opened, synced))
  }

  private static func bigFinding(
    _ file: Big, ctx: ScanContext, formatter: RelativeDateTimeFormatter
  ) -> Finding {
    let folder = tilde(file.url.deletingLastPathComponent(), home: ctx.home)
    let detail =
      file.lastOpened.map {
        folder + " · "
          + String(
            localized: "Last opened \(formatter.localizedString(for: $0, relativeTo: ctx.now))")
      } ?? folder + " · " + String(localized: "Never opened")
    var ifDeleted = String(
      localized: "It goes to the Trash. You can put it back until you empty the Trash.")
    if file.synced {
      ifDeleted +=
        " " + String(localized: "This folder syncs, so it's also removed from your other devices.")
    }
    return Finding(
      id: "bigfile:\(file.url.path)", title: file.url.lastPathComponent, category: .bigFiles,
      group: String(localized: "Big files"), safety: .review, regrowth: .gone, action: .trash,
      explanation: kindText(file.url) + " "
        + String(localized: "Clearly doesn't know what's in it."),
      ifDeleted: ifDeleted, paths: [ctx.measure(file.url)], detail: detail,
      sortDate: file.lastOpened ?? .distantPast)
  }

  private static func kindText(_ url: URL) -> String {
    let ext = url.pathExtension.lowercased()
    let type = UTType(filenameExtension: ext)
    if ext == "pkg" { return String(localized: "An installer.") }
    if let type {
      if type.conforms(to: .movie) || type.conforms(to: .video) {
        return String(localized: "A video file.")
      }
      if type.conforms(to: .diskImage) { return String(localized: "A disk image.") }
      if type.conforms(to: .archive) { return String(localized: "An archive.") }
      if type.conforms(to: .audio) { return String(localized: "An audio file.") }
    }
    return String(localized: "A file.")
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
    // Downloads has its own rules
    var skippedAtHome: Set<String> = ["library", ".trash", "downloads"]
    if !ctx.fullDiskAccess { skippedAtHome.formUnion(["desktop", "documents"]) }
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
