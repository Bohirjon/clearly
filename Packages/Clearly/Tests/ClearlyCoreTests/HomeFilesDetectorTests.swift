import ClearlySystem
import ClearlyTestSupport
import Foundation
import Testing

@testable import ClearlyCore

struct HomeFilesDetectorTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  private func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86400) }

  private func run(_ home: TempHome, fullDiskAccess: Bool = true) async -> [Finding] {
    let ctx = ScanContext(
      home: home.url, processes: FakeProcessList(arguments: []),
      apps: FakeInstalledApps(apps: []), queries: FakeQueryRunner(), now: now,
      fullDiskAccess: fullDiskAccess)
    return await HomeFilesDetector().detect(in: ctx)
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
      #expect(found[0].title == "app")
      #expect(found[0].group == "Node.js projects")
      #expect(found[0].safety == .review)
      #expect(found[0].action == .delete)
      #expect(found[0].ifDeleted.contains("npm install"))
      #expect(found[0].paths.count == 1)
      #expect(found[0].detail?.hasPrefix("~/code/app · Last changed") == true)
    }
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
}
