import ClearlyCore
import ClearlySystem
import Foundation
import os

public enum CleanOutcome: Sendable, Equatable {
  case cleaned(bytes: Int64)
  case skipped(reason: String)
  case failed(message: String)
}

public struct CleanReport: Sendable {
  public let cleanupID: UUID
  public let outcomes: [String: CleanOutcome]
  public let trashedURLs: [URL]
  public let freedBytes: Int64
}

/// The only way to remove files; every path passes `SafetyGuard`.
public actor Cleaner {
  static let blockedMessage =
    "Couldn’t delete: macOS blocked access. Grant Full Disk Access, then try again."

  private struct Refusal: LocalizedError {
    let message: String
    var errorDescription: String? { message }
  }

  private let home: URL
  private let inUse: InUseChecker
  private let runner: any ProcessRunning
  private let history: HistoryStore
  private let safety: SafetyGuard
  private let moveToTrash: @Sendable (URL) throws -> URL?
  private let log = Logger(subsystem: "app.clearly", category: "cleaning")

  init(
    context: ScanContext, runner: any ProcessRunning, history: HistoryStore,
    guard safety: SafetyGuard, trash: @escaping @Sendable (URL) throws -> URL? = systemTrash
  ) {
    home = context.home
    // Live clock: the scan's clock is stale by clean time
    inUse = InUseChecker(processes: context.processes, apps: context.apps)
    self.runner = runner
    self.history = history
    self.safety = safety
    moveToTrash = trash
  }

  // Resulting URL in the Trash
  static func systemTrash(_ url: URL) throws -> URL? {
    var result: NSURL?
    try FileManager.default.trashItem(at: url, resultingItemURL: &result)
    return result as URL?
  }

  public static func live(home: URL) -> Cleaner {
    Cleaner(
      context: .live(home: home), runner: ProcessRunner(), history: .live(),
      guard: SafetyGuard(home: home))
  }

  public func clean(
    _ findings: [Finding], onItem: @escaping @Sendable (String, CleanOutcome) -> Void = { _, _ in }
  ) async -> CleanReport {
    let cleanupID = UUID()
    let before = try? DiskSpace.freeBytes(at: home)
    var outcomes: [String: CleanOutcome] = [:]
    var trashed: [URL] = []
    for finding in findings {
      let outcome = await clean(finding, cleanupID: cleanupID, trashed: &trashed)
      outcomes[finding.id] = outcome
      onItem(finding.id, outcome)
    }
    let after = try? DiskSpace.freeBytes(at: home)
    let freed = before.flatMap { b in after.map { max(0, $0 - b) } } ?? 0
    return CleanReport(
      cleanupID: cleanupID, outcomes: outcomes, trashedURLs: trashed, freedBytes: freed)
  }

  /// Permanently deletes items this app moved to `~/.Trash`.
  public func emptyFromTrash(_ urls: [URL], cleanupID: UUID) async throws {
    let trash = home.appending(path: ".Trash").pathComponents
    var apple: Set<URL> = []
    for url in urls {
      let parts = url.pathComponents
      guard parts.count > trash.count, parts.starts(with: trash) else {
        throw SafetyViolation.protected
      }
      // Apple items stay; any other refusal stops the whole batch
      do { try safety.check(url, action: .delete) } catch .appleItem { apple.insert(url) }
    }
    func entry(_ phase: HistoryEntry.Phase, _ note: String? = nil) -> HistoryEntry {
      HistoryEntry(
        cleanupID: cleanupID, findingID: "trash.empty", title: "Empty from Trash",
        action: .delete, paths: urls.map(\.path), commands: [], bytes: 0, phase: phase,
        note: note)
    }
    try await history.append(entry(.started))
    var failure: (any Error)?
    for url in urls where exists(url) && !apple.contains(url) {
      do {
        try FileManager.default.removeItem(at: url)
        log.info("Emptied \(url.path, privacy: .private)")
      } catch  where !isMissing(error) {
        log.error("Empty failed \(url.path, privacy: .private): \(error)")
        failure = failure ?? error
      }
    }
    if failure == nil, !apple.isEmpty {
      failure = Refusal(message: "Partly emptied: \(Self.appleLeft(apple.count))")
    }
    if let failure {
      try? await history.append(entry(.failed, message(for: failure)))
      throw failure
    }
    try? await history.append(entry(.cleaned))
  }

  private func clean(_ f: Finding, cleanupID: UUID, trashed: inout [URL]) async -> CleanOutcome {
    guard f.safety != .keep, !f.isInfoOnly else {
      return .skipped(reason: f.keepReason ?? "Nothing to clean")
    }
    func entry(
      _ phase: HistoryEntry.Phase, _ bytes: Int64, _ note: String?, trashedBytes: Int64? = nil
    ) -> HistoryEntry {
      HistoryEntry(
        cleanupID: cleanupID, findingID: f.id, title: f.title, action: f.action,
        paths: f.paths.map(\.url.path), commands: f.commands, bytes: bytes, phase: phase,
        note: note, trashedBytes: trashedBytes)
    }
    // No history, no action
    do { try await history.append(entry(.started, f.bytes, nil)) } catch {
      log.error("History write failed: \(error)")
      return .failed(message: "Couldn’t write history: \(error.localizedDescription)")
    }
    let (outcome, bytes, toTrash) = await act(f, trashed: &trashed)
    let final =
      switch outcome {
      case .cleaned(let freed): entry(.cleaned, freed, nil, trashedBytes: toTrash)
      case .skipped(let reason): entry(.skipped, 0, reason, trashedBytes: 0)
      case .failed(let message): entry(.failed, bytes, message, trashedBytes: toTrash)
      }
    do { try await history.append(final) } catch { log.error("History write failed: \(error)") }
    return outcome
  }

  // Outcome, bytes freed before any failure, and the part moved to Trash
  private func act(_ f: Finding, trashed: inout [URL]) async -> (CleanOutcome, Int64, Int64) {
    guard let spec = inUseSpec(f) else {
      return (.failed(message: "Not moved: couldn’t identify the app."), 0, 0)
    }
    if let reason = inUse.reason(for: spec, paths: f.paths.map(\.url)) {
      return (.skipped(reason: "Now in use: \(reason)"), 0, 0)
    }
    if f.action == .command { return (await runCommands(f), 0, 0) }
    return removePaths(f, trashed: &trashed)
  }

  // Spec 7: no app bundle is removed while running; nil fails closed
  private func inUseSpec(_ f: Finding) -> InUseSpec? {
    var spec = f.inUse
    let toTrash = Set(f.trashPaths(home: home))
    for path in f.paths {
      guard let bundles = appBundles(at: path.url, nested: toTrash.contains(path)) else {
        return nil
      }
      for bundle in bundles {
        // Read fresh, not via Bundle's per-path cache
        let plist = NSDictionary(contentsOf: bundle.appending(path: "Contents/Info.plist"))
        guard let id = plist?["CFBundleIdentifier"] as? String, !id.isEmpty else { return nil }
        spec.apps.append(id)
      }
    }
    return spec
  }

  // Real bundles at url, or inside it when nested; nil when unreadable
  private func appBundles(at url: URL, nested: Bool) -> [URL]? {
    if isAppBundle(url) { return [url] }
    guard nested, isRealDirectory(url) else { return [] }
    let failed = OSAllocatedUnfairLock(initialState: false)
    guard
      let items = FileManager.default.enumerator(
        at: url, includingPropertiesForKeys: nil, options: [.skipsPackageDescendants],
        errorHandler: { _, _ in
          failed.withLock { $0 = true }
          return false
        })
    else { return nil }
    let found = items.compactMap { $0 as? URL }.filter(isAppBundle)
    return failed.withLock { $0 } ? nil : found
  }

  // Named .app with a real Contents folder
  private func isAppBundle(_ url: URL) -> Bool {
    url.lastPathComponent.lowercased().hasSuffix(".app")
      && isRealDirectory(url.appending(path: "Contents"))
  }

  private func isRealDirectory(_ url: URL) -> Bool {
    var info = stat()
    return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
  }

  private func runCommands(_ f: Finding) async -> CleanOutcome {
    for command in f.commands {
      let name = command.argv.joined(separator: " ")
      do {
        let result = try await command.run(with: runner)
        log.info("Ran \(name, privacy: .public): exit \(result.exitCode)")
        guard result.exitCode == 0 else {
          let stderr = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
          return .failed(
            message: stderr.isEmpty ? "\(name) exited with \(result.exitCode)" : stderr)
        }
      } catch CommandError.notFound {
        return .failed(message: "\(command.argv[0]) isn’t installed")
      } catch CommandError.timedOut {
        return .failed(message: "\(name) took too long")
      } catch {
        return .failed(message: error.localizedDescription)
      }
    }
    return .cleaned(bytes: f.bytes)
  }

  // Outcome, bytes freed before any failure, and the part moved to Trash
  private func removePaths(_ f: Finding, trashed: inout [URL]) -> (CleanOutcome, Int64, Int64) {
    let toTrash = Set(f.trashPaths(home: home))
    var freed: Int64 = 0
    var toTrashBytes: Int64 = 0
    var gone = 0
    var failure: String?
    for path in f.paths {
      let url = path.url
      let action: ActionKind = toTrash.contains(path) ? .trash : .delete
      // Nothing acts on a missing path, so check before the guard
      guard exists(url) else {
        gone += 1
        continue
      }
      do {
        try safety.check(url, action: action)
        if action == .trash {
          if let result = try moveToTrash(url) { trashed.append(result) }
          toTrashBytes += path.bytes
          log.info("Trashed \(url.path, privacy: .private)")
        } else if f.deleteContentsOnly {
          let left = try removeChildren(of: url, keeping: trashed)
          log.info("Emptied \(url.path, privacy: .private)")
          if left > 0 {
            failure = failure ?? "Partly cleaned: \(Self.appleLeft(left))"
            continue
          }
        } else {
          try FileManager.default.removeItem(at: url)
          log.info("Deleted \(url.path, privacy: .private)")
        }
        freed += path.bytes
      } catch  where isMissing(error) {
        gone += 1
      } catch {
        log.error("Clean failed \(url.path, privacy: .private): \(error)")
        failure = failure ?? message(for: error)
      }
    }
    if let failure { return (.failed(message: failure), freed, toTrashBytes) }
    if gone == f.paths.count { return (.skipped(reason: "Already gone"), 0, 0) }
    return (.cleaned(bytes: freed), freed, toTrashBytes)
  }

  // Children only, hidden included, each guarded; kept items stay
  // Returns how many Apple items were left
  private func removeChildren(of folder: URL, keeping kept: [URL]) throws -> Int {
    // Listing a link walks its target; lstat, as resourceValues can be stale
    var info = stat()
    guard lstat(folder.path, &info) == 0, info.st_mode & S_IFMT != S_IFLNK else {
      throw Refusal(message: "Not deleted: the folder is a link.")
    }
    // Names joined to the checked folder URL; the URL API may rewrite /private
    let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
    // By file identity, so path spelling can't matter
    let keep = Set(kept.compactMap(fileID))
    var apple = 0
    for child in names.map({ folder.appending(path: $0) }) {
      if let id = fileID(child), keep.contains(id) { continue }
      do { try safety.check(child, action: .delete) } catch .appleItem {
        apple += 1
        continue
      }
      do { try FileManager.default.removeItem(at: child) } catch  where isMissing(error) {}
    }
    return apple
  }

  private static func appleLeft(_ count: Int) -> String {
    "left \(count) Apple \(count == 1 ? "item" : "items") Clearly doesn’t touch."
  }

  private func fileID(_ url: URL) -> String? {
    var info = stat()
    return lstat(url.path, &info) == 0 ? "\(info.st_dev):\(info.st_ino)" : nil
  }

  private func exists(_ url: URL) -> Bool {
    var info = stat()
    return lstat(url.path, &info) == 0
  }

  private func message(for error: any Error) -> String {
    if error is SafetyViolation { return "Not deleted: Clearly doesn’t touch this location." }
    if let refusal = error as? Refusal { return refusal.message }
    if isPermission(error) { return Self.blockedMessage }
    return error.localizedDescription
  }
}

private func isMissing(_ error: any Error) -> Bool {
  let ns = error as NSError
  return ns.domain == NSCocoaErrorDomain && ns.code == NSFileNoSuchFileError
}

private func isPermission(_ error: any Error) -> Bool {
  let ns = error as NSError
  if ns.domain == NSCocoaErrorDomain,
    [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains(ns.code)
  {
    return true
  }
  if ns.domain == NSPOSIXErrorDomain, [EPERM, EACCES].contains(Int32(ns.code)) { return true }
  if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? any Error {
    return isPermission(underlying)
  }
  return false
}
