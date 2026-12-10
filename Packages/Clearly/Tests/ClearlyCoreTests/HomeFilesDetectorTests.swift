import ClearlySystem
import ClearlyTestSupport
import Foundation
import Testing

@testable import ClearlyCore

struct HomeFilesDetectorTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86400) }

  private func run(
    _ home: TempHome, fullDiskAccess: Bool = true, opened: [String: Date] = [:],
    minProjectBytes: Int64 = 0
  ) async -> [Finding] {
    let ctx = ScanContext(
      home: home.url, processes: FakeProcessList(arguments: []),
      apps: FakeInstalledApps(apps: []), queries: FakeQueryRunner(), now: now,
      lastOpened: FakeLastOpened(opened), bigFileMinBytes: 1_048_576,
      fullDiskAccess: fullDiskAccess)
    return await HomeFilesDetector(minProjectBytes: minProjectBytes).detect(in: ctx)
  }

  private func oldNode(_ home: TempHome, _ root: String = "code/app") throws {
    try home.file("\(root)/package.json", modified: ago(40))
    try home.file("\(root)/node_modules/x/index.js", bytes: 1024, modified: ago(40))
  }

  @Test func oldNodeProjectIsFound() async throws {
    let home = try TempHome()
    try oldNode(home)
    let found = await run(home)
    withExtendedLifetime(home) {
      #expect(found.count == 1)
      #expect(found[0].id == "project:\(home.url.path)/code/app")
      #expect(found[0].title == "app — node_modules")
      #expect(found[0].sortDate == nil)
      #expect(found[0].group == "Node.js projects")
      #expect(found[0].safety == .review)
      #expect(found[0].action == .delete)
      #expect(found[0].ifDeleted.contains("npm install"))
      #expect(found[0].paths.count == 1)
      #expect(found[0].detail?.hasPrefix("~/code/app · Last changed") == true)
    }
  }

  @Test func smallProjectIsSkipped() async throws {
    let home = try TempHome()
    try oldNode(home)
    let found = await run(home, minProjectBytes: 52_428_800)
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func downloadsIsLeftToItsRules() async throws {
    let home = try TempHome()
    try big(home, "Downloads/Course/lesson.mov")
    let found = bigFiles(await run(home))
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func recentProjectIsSkipped() async throws {
    let home = try TempHome()
    try oldNode(home)
    try home.file("code/app/src/main.js", modified: ago(2))
    let found = await run(home)
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func gitChangesDontCount() async throws {
    let home = try TempHome()
    try oldNode(home)
    try home.file("code/app/.git/FETCH_HEAD", modified: ago(1))
    let found = await run(home)
    withExtendedLifetime(home) { #expect(found.count == 1) }
  }

  @Test func folderWithoutMarkerIsIgnored() async throws {
    let home = try TempHome()
    try home.file("code/target/x", bytes: 10, modified: ago(40))
    let found = await run(home)
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func dotnetFindsBinAndObj() async throws {
    let home = try TempHome()
    try home.file("svc/Api.csproj", modified: ago(40))
    try home.file("svc/bin/a", bytes: 10, modified: ago(40))
    try home.file("svc/obj/b", bytes: 10, modified: ago(40))
    let found = await run(home)
    withExtendedLifetime(home) {
      #expect(found.count == 1)
      #expect(found[0].paths.count == 2)
      #expect(found[0].group == ".NET projects")
      #expect(found[0].title == "svc — bin + obj")
    }
  }

  @Test func skipsLibraryHiddenAndSymlinks() async throws {
    let home = try TempHome()
    try oldNode(home, "code/app")
    try oldNode(home, "Library/p")
    try oldNode(home, ".hidden/p")
    try home.symlink("link", to: home.url.appendingPathComponent("code"))
    let found = await run(home)
    withExtendedLifetime(home) {
      #expect(found.map(\.id) == ["project:\(home.url.path)/code/app"])
    }
  }

  @Test func symlinkLoopTerminates() async throws {
    let home = try TempHome()
    try home.dir("a")
    try home.symlink("a/loop", to: home.url.appendingPathComponent("a"))
    try oldNode(home)
    let found = await run(home)
    withExtendedLifetime(home) { #expect(found.count == 1) }
  }

  @Test func unreadableFolderIsSkipped() async throws {
    let home = try TempHome()
    try oldNode(home)
    let locked = try home.dir("locked")
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
    defer {
      try? FileManager.default.setAttributes(
        [.posixPermissions: 0o755], ofItemAtPath: locked.path)
    }
    let found = await run(home)
    withExtendedLifetime(home) { #expect(found.count == 1) }
  }

  @Test func cancelReturnsEmpty() async throws {
    let home = try TempHome()
    try oldNode(home)
    for i in 0..<2000 { try home.file("many/f\(i)") }
    let task = Task { await run(home) }
    task.cancel()
    let found = await task.value
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func hiddenVenvIsRecognised() async throws {
    let home = try TempHome()
    try home.file("py/pyproject.toml", modified: ago(40))
    try home.file("py/.venv/lib/x", bytes: 10, modified: ago(1))
    let found = await run(home)
    withExtendedLifetime(home) {
      #expect(found.count == 1)
      #expect(found[0].group == "Python projects")
    }
  }

  @Test func withoutFullDiskAccessDocumentsIsSkipped() async throws {
    let home = try TempHome()
    try oldNode(home, "Documents/p")
    try oldNode(home, "code/app")
    let without = await run(home, fullDiskAccess: false)
    let with = await run(home)
    withExtendedLifetime(home) {
      #expect(without.count == 1)
      #expect(with.count == 2)
    }
  }

  @Test func homeLevelProjectIgnoresLibrary() async throws {
    let home = try TempHome()
    try oldNode(home, ".")
    try home.file("Library/x/recent", modified: ago(1))
    let found = await run(home)
    withExtendedLifetime(home) { #expect(found.count == 1) }
  }

  @Test func dsStoreDoesntMakeProjectActive() async throws {
    let home = try TempHome()
    try oldNode(home)
    try home.file("code/app/.DS_Store", modified: ago(1))
    let found = await run(home)
    withExtendedLifetime(home) { #expect(found.count == 1) }
  }

  private func big(_ home: TempHome, _ rel: String, bytes: Int = 2_097_152, age: Double = 200)
    throws
  {
    let url = try home.file(rel, modified: ago(age))
    try Data(repeating: 7, count: bytes).write(to: url)
    try FileManager.default.setAttributes([.modificationDate: ago(age)], ofItemAtPath: url.path)
  }

  private func bigFiles(_ found: [Finding]) -> [Finding] {
    found.filter { $0.category == .bigFiles }
  }

  @Test func bigOldFileIsFound() async throws {
    let home = try TempHome()
    try big(home, "Movies/trip.mov")
    let found = bigFiles(await run(home))
    withExtendedLifetime(home) {
      #expect(found.count == 1)
      #expect(found[0].id == "bigfile:\(home.url.path)/Movies/trip.mov")
      #expect(found[0].action == .trash)
      #expect(found[0].safety == .review)
      #expect(found[0].sortDate == .distantPast)
      #expect(found[0].detail == "~/Movies · Never opened")
      #expect(found[0].explanation.hasPrefix("A video file."))
    }
  }

  @Test func smallFileIsSkipped() async throws {
    let home = try TempHome()
    try big(home, "Movies/small.mov", bytes: 524_288)
    let found = bigFiles(await run(home))
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func recentlyOpenedIsSkipped() async throws {
    let home = try TempHome()
    try big(home, "Movies/trip.mov")
    let path = home.url.appendingPathComponent("Movies/trip.mov").path
    let found = bigFiles(await run(home, opened: [path: ago(3)]))
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func oldOpenedIsListedWithDate() async throws {
    let home = try TempHome()
    try big(home, "Movies/trip.mov")
    let path = home.url.appendingPathComponent("Movies/trip.mov").path
    let found = bigFiles(await run(home, opened: [path: ago(100)]))
    withExtendedLifetime(home) {
      #expect(found.count == 1)
      #expect(found[0].sortDate == ago(100))
      #expect(found[0].detail?.contains("Last opened") == true)
    }
  }

  @Test func recentlyModifiedIsSkipped() async throws {
    let home = try TempHome()
    try big(home, "Movies/trip.mov", age: 3)
    let found = bigFiles(await run(home))
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func hiddenFileIsNotBig() async throws {
    let home = try TempHome()
    try big(home, "Movies/.secret.mov")
    let found = bigFiles(await run(home))
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func fileInsideNodeModulesIsNotBig() async throws {
    let home = try TempHome()
    try home.file("code/app/package.json", modified: ago(1))
    try home.file("code/app/src/a.js", modified: ago(0))
    try big(home, "code/app/node_modules/big.bin")
    let found = await run(home)
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func syncedFolderAddsWarning() async throws {
    let home = try TempHome()
    try big(home, "Dropbox/old.zip")
    try big(home, "Movies/plain.zip")
    let found = bigFiles(await run(home)).sorted { $0.id < $1.id }
    withExtendedLifetime(home) {
      #expect(found.count == 2)
      #expect(found[0].ifDeleted.contains("other devices"))
      #expect(!found[1].ifDeleted.contains("other devices"))
      #expect(found[0].explanation.hasPrefix("An archive."))
    }
  }

  @Test func skipsDatalessFiles() {
    #expect(HomeFilesDetector.isDataless(flags: 0x4000_0000))
    #expect(!HomeFilesDetector.isDataless(flags: 0))
  }
}
