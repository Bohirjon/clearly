import ClearlyCore
import ClearlySystem
import ClearlyTestSupport
import Foundation
import Testing
import os

@testable import ClearlyCleaning

private let blocked =
  "Couldn’t delete: macOS blocked access. Grant Full Disk Access, then try again."

private func finding(
  _ id: String, action: ActionKind = .delete, paths: [URL] = [], bytes: Int64 = 10,
  commands: [CleanCommand] = [], commandBytes: Int64 = 0, inUse: InUseSpec = InUseSpec(),
  contentsOnly: Bool = false
) -> Finding {
  Finding(
    id: id, title: "Title \(id)", category: .caches, group: "G", safety: .safe,
    regrowth: .regenerates, action: action, commands: commands, explanation: "e",
    ifDeleted: "d", paths: paths.map { MeasuredPath(url: $0, bytes: bytes, partial: false) },
    commandBytes: commandBytes, inUse: inUse, deleteContentsOnly: contentsOnly)
}

private func exists(_ url: URL) -> Bool {
  var info = stat()
  return lstat(url.path, &info) == 0
}

struct CleanerTests {
  let home: TempHome
  let history: HistoryStore

  init() throws {
    home = try TempHome()
    history = HistoryStore(fileURL: home.url.appending(path: "state/history.jsonl"))
  }

  private func cleaner(
    processes: FakeProcessList = FakeProcessList(), runner: FakeProcessRunner = FakeProcessRunner(),
    applications: URL = URL(filePath: "/Applications"), trashInHome: Bool = false
  ) -> Cleaner {
    let ctx = ScanContext(
      home: home.url, processes: processes, apps: FakeInstalledApps(),
      queries: FakeQueryRunner(), now: Date())
    let trash = home.url.appending(path: ".Trash")
    // Test Trash inside the temp home, never the real one
    let moveToHomeTrash: @Sendable (URL) throws -> URL? = { url in
      let target = trash.appending(path: url.lastPathComponent)
      try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
      try FileManager.default.moveItem(at: url, to: target)
      return target
    }
    return Cleaner(
      context: ctx, runner: runner, history: history,
      guard: SafetyGuard(home: home.url, applications: applications),
      trash: trashInHome ? moveToHomeTrash : Cleaner.systemTrash)
  }

  // User-owned app bundle with a bundle ID
  private func app(in dir: TempHome, _ rel: String = "Foo.app", id: String?) throws -> URL {
    let app = try dir.dir(rel)
    let plist: [String: String] = id.map { ["CFBundleIdentifier": $0] } ?? [:]
    let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    try dir.file("\(rel)/Contents/Info.plist")
    try data.write(to: app.appending(path: "Contents/Info.plist"))
    return app
  }

  @Test func deletesWholeFinding() async throws {
    let a = try home.file("Library/Caches/A/data.bin", bytes: 100).deletingLastPathComponent()
    let b = try home.file("Library/Caches/B/data.bin", bytes: 100).deletingLastPathComponent()
    let report = await cleaner().clean([finding("f", paths: [a, b])])
    #expect(report.outcomes["f"] == .cleaned(bytes: 20))
    #expect(!exists(a) && !exists(b))
    #expect(exists(home.url.appending(path: "Library/Caches")))
    #expect(report.trashedURLs.isEmpty)
  }

  @Test func deleteContentsOnlyKeepsFolder() async throws {
    let trash = try home.dir(".Trash")
    try home.file(".Trash/a.txt")
    try home.file(".Trash/.hidden")
    try home.file(".Trash/sub/x")
    let report = await cleaner().clean([finding("t", paths: [trash], contentsOnly: true)])
    #expect(report.outcomes["t"] == .cleaned(bytes: 10))
    #expect(exists(trash))
    #expect(try FileManager.default.contentsOfDirectory(atPath: trash.path).isEmpty)
  }

  @Test func emptyingTrashKeepsWhatThisCleanupTrashed() async throws {
    let old = try home.file(".Trash/old.txt")
    let backup = try home.file("Library/Application Support/MobileSync/Backup/D1/x")
      .deletingLastPathComponent()
    let trash = home.url.appending(path: ".Trash")
    var big = finding("backup", action: .trash, paths: [backup])
    big.paths[0] = MeasuredPath(url: backup, bytes: 100, partial: false)
    // Size order: the backup is trashed before the Trash is emptied
    let report = await cleaner(trashInHome: true).clean([
      big, finding("trash", paths: [trash], contentsOnly: true),
    ])
    #expect(report.outcomes["backup"] == .cleaned(bytes: 100))
    #expect(report.outcomes["trash"] == .cleaned(bytes: 10))
    #expect(report.trashedURLs == [trash.appending(path: "D1")])
    #expect(report.trashedURLs.allSatisfy(exists))
    #expect(!exists(old) && !exists(backup))
  }

  @Test func appleChildIsLeftAndRestIsCleaned() async throws {
    let trash = try home.dir(".Trash")
    for name in ["a", "com.apple.x.plist", "m", "z"] { try home.file(".Trash/\(name)") }
    let report = await cleaner().clean([finding("t", paths: [trash], contentsOnly: true)])
    #expect(
      report.outcomes["t"]
        == .failed(message: "Partly cleaned: left 1 Apple item Clearly doesn’t touch."))
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: trash.path) == ["com.apple.x.plist"])
  }

  @Test func emptyFromTrashLeavesAppleItemsAndEmptiesRest() async throws {
    let a = try home.file(".Trash/a")
    let apple = try home.file(".Trash/com.apple.y")
    let b = try home.file(".Trash/b")
    await #expect(throws: (any Error).self) {
      try await cleaner().emptyFromTrash([a, apple, b], cleanupID: UUID())
    }
    do {
      try await cleaner().emptyFromTrash([apple], cleanupID: UUID())
    } catch {
      #expect(
        error.localizedDescription == "Partly emptied: left 1 Apple item Clearly doesn’t touch.")
    }
    #expect(!exists(a) && !exists(b) && exists(apple))
  }

  @Test func symlinkRemovedTargetUntouched() async throws {
    let precious = try home.file("Documents/precious.txt", bytes: 5)
    let docs = precious.deletingLastPathComponent()
    let link = try home.symlink("Library/Caches/App/docs", to: docs)
    let trash = try home.dir(".Trash")
    let trashLink = try home.symlink(".Trash/docs", to: docs)
    let report = await cleaner().clean([
      finding("link", paths: [link]), finding("contents", paths: [trash], contentsOnly: true),
    ])
    #expect(report.outcomes["link"] == .cleaned(bytes: 10))
    #expect(report.outcomes["contents"] == .cleaned(bytes: 10))
    #expect(!exists(link) && !exists(trashLink))
    #expect(exists(precious))
  }

  @Test func symlinkedContentsFolderIsNotFollowed() async throws {
    let precious = try home.file("Documents/precious.txt", bytes: 5)
    let link = try home.symlink(".Trash", to: precious.deletingLastPathComponent())
    let report = await cleaner().clean([finding("t", paths: [link], contentsOnly: true)])
    guard case .failed = report.outcomes["t"] else {
      Issue.record("expected failure, got \(String(describing: report.outcomes["t"]))")
      return
    }
    #expect(exists(precious) && exists(link))
  }

  @Test func swappedContentsFolderWithStaleCacheIsNotFollowed() async throws {
    let precious = try home.file("Documents/precious.txt", bytes: 5)
    let folder = try home.file("Library/Developer/DerivedData/x").deletingLastPathComponent()
    // Scan-time lookup caches isSymbolicLink == false
    #expect(try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false)
    // Path APIs, so the URL's cached values stay stale
    try FileManager.default.removeItem(atPath: folder.path)
    try FileManager.default.createSymbolicLink(
      atPath: folder.path, withDestinationPath: precious.deletingLastPathComponent().path)
    let report = await cleaner().clean([finding("d", paths: [folder], contentsOnly: true)])
    #expect(report.outcomes["d"] == .failed(message: "Not deleted: the folder is a link."))
    #expect(exists(precious) && exists(folder))
  }

  @Test func dotSegmentPathIsRefused() async throws {
    let precious = try home.file("Documents/sub/precious.txt", bytes: 5)
    try home.symlink("Library/Caches/link", to: precious.deletingLastPathComponent())
    let sneaky = home.url.appending(path: "Library/Caches/link/../sub/precious.txt")
    let report = await cleaner().clean([finding("s", paths: [sneaky])])
    guard case .failed = report.outcomes["s"] else {
      Issue.record("expected failure, got \(String(describing: report.outcomes["s"]))")
      return
    }
    #expect(exists(precious))
  }

  @Test func runningAppIsNotTrashed() async throws {
    let apps = try TempHome()
    let foo = try app(in: apps, id: "com.example.foo")
    let running = FakeProcessList(bundleIDs: ["com.example.foo"])
    let report = await cleaner(processes: running, applications: apps.url)
      .clean([finding("app", action: .trash, paths: [foo])])
    defer { for url in report.trashedURLs { try? FileManager.default.removeItem(at: url) } }
    #expect(report.outcomes["app"] == .skipped(reason: "Now in use: com.example.foo is running"))
    #expect(exists(foo) && report.trashedURLs.isEmpty)
  }

  @Test func runningAppInHomeIsNotTrashedOrDeleted() async throws {
    let foo = try app(in: home, "Applications/Foo.app", id: "com.example.foo")
    let bar = try app(in: home, "Applications/Tools/Bar.app", id: "com.example.bar")
    let running = FakeProcessList(bundleIDs: ["com.example.foo", "com.example.bar"])
    let report = await cleaner(processes: running).clean([
      finding("foo", action: .trash, paths: [foo]), finding("bar", action: .trash, paths: [bar]),
      finding("del", paths: [foo]),
    ])
    defer { for url in report.trashedURLs { try? FileManager.default.removeItem(at: url) } }
    #expect(report.outcomes["foo"] == .skipped(reason: "Now in use: com.example.foo is running"))
    #expect(report.outcomes["bar"] == .skipped(reason: "Now in use: com.example.bar is running"))
    #expect(report.outcomes["del"] == .skipped(reason: "Now in use: com.example.foo is running"))
    #expect(exists(foo) && exists(bar) && report.trashedURLs.isEmpty)
  }

  @Test func appNamedFolderWithoutContentsCleans() async throws {
    let name = "com.foo-\(UUID().uuidString).app"
    let cache = try home.file("Library/Caches/\(name)/x").deletingLastPathComponent()
    let storage = try home.file("Library/HTTPStorages/\(name)/x").deletingLastPathComponent()
    let report = await cleaner().clean([finding("left", action: .trash, paths: [cache, storage])])
    defer { for url in report.trashedURLs { try? FileManager.default.removeItem(at: url) } }
    #expect(report.outcomes["left"] == .cleaned(bytes: 20))
    #expect(report.trashedURLs.count == 1)
    #expect(!exists(cache) && !exists(storage))
  }

  @Test func runningAppInsideTrashedFolderIsSkipped() async throws {
    let tool = try app(in: home, "Downloads/Tool-v2/Tool.app", id: "com.example.tool")
    let folder = tool.deletingLastPathComponent()
    let running = FakeProcessList(bundleIDs: ["com.example.tool"])
    let report = await cleaner(processes: running)
      .clean([finding("dl", action: .trash, paths: [folder])])
    defer { for url in report.trashedURLs { try? FileManager.default.removeItem(at: url) } }
    #expect(report.outcomes["dl"] == .skipped(reason: "Now in use: com.example.tool is running"))
    #expect(exists(tool) && report.trashedURLs.isEmpty)
  }

  @Test func idleAppInsideTrashedFolderIsTrashed() async throws {
    let rel = "Downloads/Tool-\(UUID().uuidString)/Tool.app"
    let tool = try app(in: home, rel, id: "com.example.tool")
    let folder = tool.deletingLastPathComponent()
    let report = await cleaner().clean([finding("dl", action: .trash, paths: [folder])])
    defer { for url in report.trashedURLs { try? FileManager.default.removeItem(at: url) } }
    #expect(report.outcomes["dl"] == .cleaned(bytes: 10))
    #expect(report.trashedURLs.count == 1 && !exists(folder))
  }

  @Test func unreadableTrashedFolderIsRefused() async throws {
    let locked = try home.file("Downloads/Box/Locked/x").deletingLastPathComponent()
    let folder = locked.deletingLastPathComponent()
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
    }
    let report = await cleaner().clean([finding("dl", action: .trash, paths: [folder])])
    defer {
      // Unlock before removal if a regression trashed it
      for url in report.trashedURLs {
        try? FileManager.default.setAttributes(
          [.posixPermissions: 0o755], ofItemAtPath: url.appending(path: "Locked").path)
        try? FileManager.default.removeItem(at: url)
      }
    }
    #expect(report.outcomes["dl"] == .failed(message: "Not moved: couldn’t identify the app."))
    #expect(exists(folder) && report.trashedURLs.isEmpty)
  }

  @Test func appInHomeWithoutBundleIDIsNotTrashed() async throws {
    let foo = try app(in: home, "Applications/Foo.app", id: nil)
    let report = await cleaner().clean([finding("foo", action: .trash, paths: [foo])])
    defer { for url in report.trashedURLs { try? FileManager.default.removeItem(at: url) } }
    #expect(report.outcomes["foo"] == .failed(message: "Not moved: couldn’t identify the app."))
    #expect(exists(foo) && report.trashedURLs.isEmpty)
  }

  @Test func appWithoutBundleIDIsNotTrashed() async throws {
    let apps = try TempHome()
    let foo = try app(in: apps, id: nil)
    let report = await cleaner(applications: apps.url)
      .clean([finding("app", action: .trash, paths: [foo])])
    defer { for url in report.trashedURLs { try? FileManager.default.removeItem(at: url) } }
    guard case .failed = report.outcomes["app"] else {
      Issue.record("expected failure, got \(String(describing: report.outcomes["app"]))")
      return
    }
    #expect(exists(foo) && report.trashedURLs.isEmpty)
  }

  @Test func vanishedPathIsAlreadyGone() async throws {
    let gone = home.url.appending(path: "Library/Caches/Gone")
    let kept = try home.file("Library/Caches/Here/x").deletingLastPathComponent()
    let report = await cleaner().clean([
      finding("gone", paths: [gone]), finding("partly", paths: [gone, kept]),
    ])
    #expect(report.outcomes["gone"] == .skipped(reason: "Already gone"))
    #expect(report.outcomes["partly"] == .cleaned(bytes: 10))
    #expect(!exists(kept))
  }

  @Test func vanishedApplicationsAppIsAlreadyGone() async throws {
    let apps = try TempHome()
    let gone = apps.url.appending(path: "Gone.app")
    let report = await cleaner(applications: apps.url)
      .clean([finding("app", action: .trash, paths: [gone])])
    #expect(report.outcomes["app"] == .skipped(reason: "Already gone"))
  }

  @Test func becameInUseIsSkipped() async throws {
    let dir = try home.file("Library/Caches/Xcode/x").deletingLastPathComponent()
    let f = finding("x", paths: [dir], inUse: InUseSpec(processes: ["Xcode"]))
    let report = await cleaner(processes: FakeProcessList(executables: ["Xcode"])).clean([f])
    #expect(report.outcomes["x"] == .skipped(reason: "Now in use: Xcode is running"))
    #expect(exists(dir))
  }

  @Test func oddCharacterPathsDeleted() async throws {
    let names = ["Comet Apps [1].localized", "Ünïcødé 日本 é", "*?{a,b}", "it's \"quoted\" $HOME"]
    let urls = try names.map { try home.file("Library/Caches/\($0)/f").deletingLastPathComponent() }
    let sibling = try home.file("Library/Caches/Comet Apps 1.localized/f")
    let report = await cleaner().clean([finding("odd", paths: urls)])
    #expect(report.outcomes["odd"] == .cleaned(bytes: 40))
    #expect(urls.allSatisfy { !exists($0) })
    #expect(exists(sibling))
  }

  @Test func trashRecordsResultingURL() async throws {
    let file = try home.file("Downloads/clearly-test-\(UUID().uuidString).dmg", bytes: 3)
    let report = await cleaner().clean([finding("dmg", action: .trash, paths: [file])])
    defer { for url in report.trashedURLs { try? FileManager.default.removeItem(at: url) } }
    #expect(report.outcomes["dmg"] == .cleaned(bytes: 10))
    #expect(report.trashedURLs.count == 1)
    #expect(report.trashedURLs.allSatisfy(exists))
    #expect(report.trashedURLs.first?.lastPathComponent == file.lastPathComponent)
    #expect(!exists(file))
  }

  @Test func leftoverCacheIsDeletedNotTrashed() async throws {
    let id = "com.example.clearly-test-\(UUID().uuidString)"
    let cache = try home.file("Library/Caches/\(id)/c").deletingLastPathComponent()
    let support = try home.file("Library/Application Support/\(id)/s").deletingLastPathComponent()
    let report = await cleaner().clean([finding("left", action: .trash, paths: [cache, support])])
    defer { for url in report.trashedURLs { try? FileManager.default.removeItem(at: url) } }
    #expect(report.outcomes["left"] == .cleaned(bytes: 20))
    #expect(report.trashedURLs.count == 1)
    #expect(report.trashedURLs.first?.lastPathComponent == id)
    #expect(!exists(cache) && !exists(support))
  }

  @Test func cachesOnlyTrashFindingRecordsNoTrashedBytes() async throws {
    let id = "com.example.clearly-test-\(UUID().uuidString)"
    let cache = try home.file("Library/Caches/\(id)/c").deletingLastPathComponent()
    let report = await cleaner().clean([finding("left", action: .trash, paths: [cache])])
    #expect(report.trashedURLs.isEmpty)
    let final = try await history.load().last
    #expect(final?.phase == .cleaned)
    #expect(final?.trashedBytes == 0)
  }

  @Test func mixedFindingRecordsOnlyTrashedPathBytes() async throws {
    let id = "com.example.clearly-test-\(UUID().uuidString)"
    let cache = try home.file("Library/Caches/\(id)/c").deletingLastPathComponent()
    let support = try home.file("Library/Application Support/\(id)/s").deletingLastPathComponent()
    var f = finding("left", action: .trash)
    f.paths = [
      MeasuredPath(url: cache, bytes: 7, partial: false),
      MeasuredPath(url: support, bytes: 5, partial: false),
    ]
    let report = await cleaner().clean([f])
    defer { for url in report.trashedURLs { try? FileManager.default.removeItem(at: url) } }
    let final = try await history.load().last
    #expect(final?.bytes == 12)
    #expect(final?.trashedBytes == 5)
  }

  @Test func historyLineWithoutTrashedBytesDecodes() async throws {
    let line = """
      {"action":"trash","bytes":12,"cleanupID":"\(UUID().uuidString)","commands":[],\
      "date":"2026-11-14T09:12:00Z","findingID":"old","paths":["/x"],"phase":"cleaned",\
      "title":"Old"}

      """
    let file = home.url.appending(path: "state/history.jsonl")
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(line.utf8).write(to: file)
    let entries = try await history.load()
    #expect(entries.map(\.findingID) == ["old"])
    #expect(entries.first?.trashedBytes == nil)
  }

  @Test func commandRunsFixedArgv() async throws {
    #expect(
      CleanCommand.simctlDeleteUnavailable.argv == ["xcrun", "simctl", "delete", "unavailable"])
    #expect(CleanCommand.dockerPruneImages.argv == ["docker", "image", "prune", "-a", "-f"])
    #expect(CleanCommand.dockerPruneBuildCache.argv == ["docker", "builder", "prune", "-a", "-f"])
    let ok = CommandResult(exitCode: 0, stdout: "", stderr: "")
    let runner = FakeProcessRunner(responses: ["docker image prune -a -f": .success(ok)])
    let f = finding("docker", action: .command, commands: [.dockerPruneImages], commandBytes: 500)
    let report = await cleaner(runner: runner).clean([f])
    #expect(runner.calls == ["docker image prune -a -f"])
    #expect(report.outcomes["docker"] == .cleaned(bytes: 500))
  }

  @Test func commandFailureReported() async throws {
    let bad = CommandResult(exitCode: 1, stdout: "", stderr: "daemon not running\n")
    let runner = FakeProcessRunner(responses: ["docker image prune -a -f": .success(bad)])
    let f = finding(
      "docker", action: .command, commands: [.dockerPruneImages, .dockerPruneBuildCache])
    let report = await cleaner(runner: runner).clean([f])
    #expect(report.outcomes["docker"] == .failed(message: "daemon not running"))
    #expect(runner.calls == ["docker image prune -a -f"])
    let phases = try await history.load().map(\.phase)
    #expect(phases == [.started, .failed])
  }

  @Test func historyHasStartedAndFinal() async throws {
    let dir = try home.file("Library/Caches/A/x").deletingLastPathComponent()
    let report = await cleaner().clean([finding("a", paths: [dir])])
    let entries = try await history.load()
    #expect(entries.map(\.phase) == [.started, .cleaned])
    #expect(entries.allSatisfy { $0.cleanupID == report.cleanupID && $0.findingID == "a" })
    #expect(entries.allSatisfy { $0.paths == [dir.path] && $0.action == .delete })
    #expect(entries.last?.bytes == 10)
    #expect(entries.first?.title == "Title a")
  }

  @Test func guardViolationFails() async throws {
    let docs = try home.file("Documents/x").deletingLastPathComponent()
    let report = await cleaner().clean([finding("d", paths: [docs])])
    guard case .failed = report.outcomes["d"] else {
      Issue.record("expected failure, got \(String(describing: report.outcomes["d"]))")
      return
    }
    #expect(exists(docs))
  }

  @Test func emptyFromTrashRejectsOutsideTrash() async throws {
    let inTrash = try home.file(".Trash/a")
    let outside = try home.file("Library/Caches/A/x")
    let trash = home.url.appending(path: ".Trash")
    for url in [outside, trash] {
      await #expect(throws: SafetyViolation.protected) {
        try await cleaner().emptyFromTrash([inTrash, url], cleanupID: UUID())
      }
    }
    #expect(exists(inTrash) && exists(outside))
    #expect(try await history.load().isEmpty)
  }

  @Test func emptyFromTrashRejectsDotSegments() async throws {
    let precious = try home.file("Documents/sub/precious.txt")
    try home.symlink(".Trash/link", to: precious.deletingLastPathComponent())
    let sneaky = home.url.appending(path: ".Trash/link/../sub/precious.txt")
    await #expect(throws: SafetyViolation.protected) {
      try await cleaner().emptyFromTrash([sneaky], cleanupID: UUID())
    }
    #expect(exists(precious))
  }

  @Test func emptyFromTrashWritesHistory() async throws {
    let a = try home.file(".Trash/a")
    let b = try home.file(".Trash/b dir/x").deletingLastPathComponent()
    let id = UUID()
    try await cleaner().emptyFromTrash([a, b], cleanupID: id)
    #expect(!exists(a) && !exists(b))
    let entries = try await history.load()
    #expect(entries.map(\.phase) == [.started, .cleaned])
    #expect(entries.allSatisfy { $0.cleanupID == id && $0.action == .delete })
    #expect(entries.first?.paths == [a.path, b.path])
  }

  @Test func onItemCalledPerFindingInOrder() async throws {
    let seen = OSAllocatedUnfairLock(initialState: [String]())
    let dirs = try ["c", "a", "b"].map { try home.file("Library/Caches/\($0)/x") }
    let findings = zip(["c", "a", "b"], dirs).map { finding($0, paths: [$1]) }
    _ = await cleaner().clean(findings) { id, outcome in
      seen.withLock { $0.append("\(id):\(outcome == .cleaned(bytes: 10))") }
    }
    #expect(seen.withLock { $0 } == ["c:true", "a:true", "b:true"])
  }

  @Test func permissionErrorHasFDAMessage() async throws {
    let locked = try home.dir("Library/Caches/Locked")
    let file = try home.file("Library/Caches/Locked/f")
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
    }
    let report = await cleaner().clean([finding("p", paths: [file])])
    #expect(report.outcomes["p"] == .failed(message: blocked))
    #expect(exists(file))
    #expect(try await history.load().map(\.phase) == [.started, .failed])
  }
}
