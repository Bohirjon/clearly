import ClearlySystem
import ClearlyTestSupport
import Foundation
import Testing

@testable import ClearlyCore

struct InUseCheckerTests {
  private func checker(
    _ list: FakeProcessList = FakeProcessList(), apps: [InstalledApp] = [],
    now: Date = Date()
  ) -> InUseChecker {
    InUseChecker(processes: list, apps: FakeInstalledApps(apps: apps), now: { now })
  }

  private let slack = InstalledApp(
    url: URL(fileURLWithPath: "/Applications/Slack.app"), bundleID: "com.tinyspeck.slackmacgap",
    fileName: "Slack.app", bundleName: "Slack")

  @Test func freeWhenNothingMatches() {
    let spec = InUseSpec(apps: ["a.b"], processes: ["x"])
    #expect(checker().reason(for: spec, paths: []) == nil)
  }

  @Test func appRunning() {
    let c = checker(FakeProcessList(bundleIDs: [slack.bundleID]), apps: [slack])
    let spec = InUseSpec(apps: [slack.bundleID])
    #expect(c.reason(for: spec, paths: []) == "Slack is running")
    #expect(
      checker(FakeProcessList(bundleIDs: ["q.r"])).reason(for: InUseSpec(apps: ["q.r"]), paths: [])
        == "q.r is running")
  }

  @Test func ownerAppRunningMatchesFolderName() {
    let c = checker(FakeProcessList(bundleIDs: [slack.bundleID]), apps: [slack])
    let path = URL(fileURLWithPath: "/h/Library/Caches/com.tinyspeck.slackmacgap")
    #expect(c.reason(for: InUseSpec(ownerAppRunning: true), paths: [path]) == "Slack is running")
    #expect(c.reason(for: InUseSpec(), paths: [path]) == nil)
  }

  @Test func processRunning() {
    let c = checker(FakeProcessList(executables: ["gradle"]))
    #expect(c.reason(for: InUseSpec(processes: ["gradle"]), paths: []) == "gradle is running")
  }

  @Test func emulatorRunningByName() {
    let c = checker(FakeProcessList(arguments: [["qemu-system-aarch64", "-avd", "Pixel_7a"]]))
    #expect(
      c.reason(for: InUseSpec(emulator: "Pixel_7a"), paths: [])
        == "Emulator \"Pixel_7a\" is running")
    #expect(c.reason(for: InUseSpec(emulator: "Pixel_8"), paths: []) == nil)
  }

  @Test func emulatorArgsUnreadableIsConservative() {
    let c = checker(FakeProcessList(arguments: nil))
    #expect(
      c.reason(for: InUseSpec(emulator: "Pixel_7a"), paths: [])
        == "An Android emulator is running")
  }

  @Test func recentlyModified() throws {
    let home = try TempHome()
    defer { withExtendedLifetime(home) {} }
    let now = Date()
    let dir = try home.dir("cache")
    try home.file("cache/f", modified: now.addingTimeInterval(-3600))
    try FileManager.default.setAttributes(
      [.modificationDate: now.addingTimeInterval(-100 * 3600)], ofItemAtPath: dir.path)
    let c = checker(now: now)
    #expect(
      c.reason(for: InUseSpec(modifiedWithinHours: 24), paths: [dir])
        == "Changed in the last 24 hours")
    #expect(
      c.reason(for: InUseSpec(modifiedWithinHours: 1.5), paths: [dir])
        == "Changed in the last 1.5 hours")
  }

  @Test func oldModificationIsFree() throws {
    let home = try TempHome()
    defer { withExtendedLifetime(home) {} }
    let now = Date()
    let old = now.addingTimeInterval(-100 * 3600)
    let dir = try home.dir("cache")
    try home.file("cache/f", modified: old)
    try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: dir.path)
    #expect(checker(now: now).reason(for: InUseSpec(modifiedWithinHours: 24), paths: [dir]) == nil)
  }

  @Test func ownOwnRecentMtimeTriggersWithoutChildren() throws {
    let home = try TempHome()
    defer { withExtendedLifetime(home) {} }
    let now = Date()
    let file = try home.file("f", modified: now.addingTimeInterval(-3600))
    #expect(
      checker(now: now).reason(for: InUseSpec(modifiedWithinHours: 2), paths: [file])
        == "Changed in the last 2 hours")
  }

  @Test func windowShorterThanChildAgeIsFree() throws {
    let home = try TempHome()
    defer { withExtendedLifetime(home) {} }
    let now = Date()
    let old = now.addingTimeInterval(-100 * 3600)
    let dir = try home.dir("cache")
    try home.file("cache/f", modified: now.addingTimeInterval(-3600))
    try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: dir.path)
    #expect(checker(now: now).reason(for: InUseSpec(modifiedWithinHours: 0.5), paths: [dir]) == nil)
  }

  @Test func earlierReasonsWin() throws {
    let home = try TempHome()
    defer { withExtendedLifetime(home) {} }
    let now = Date()
    let file = try home.file("f", modified: now)
    let list = FakeProcessList(
      bundleIDs: ["a.b"], executables: ["gradle"], arguments: [["qemu", "-avd", "P"]])
    let c = checker(list, now: now)
    var spec = InUseSpec(
      apps: ["a.b"], processes: ["gradle"], modifiedWithinHours: 1, emulator: "P")
    #expect(c.reason(for: spec, paths: [file]) == "a.b is running")
    spec.apps = []
    #expect(c.reason(for: spec, paths: [file]) == "gradle is running")
    spec.processes = []
    #expect(c.reason(for: spec, paths: [file]) == "Emulator \"P\" is running")
    spec.emulator = nil
    #expect(c.reason(for: spec, paths: [file]) == "Changed in the last 1 hours")
  }

  @Test func ownerAppRunningIgnoresOtherFolders() {
    let c = checker(FakeProcessList(bundleIDs: ["other.app"]))
    let path = URL(fileURLWithPath: "/h/Library/Caches/com.example.idle")
    #expect(c.reason(for: InUseSpec(ownerAppRunning: true), paths: [path]) == nil)
  }

  @Test func unreadableExistingDirectoryIsConservative() throws {
    let home = try TempHome()
    let dir = try home.dir("locked")
    try home.file("locked/f")
    let old = Date().addingTimeInterval(-100 * 3600)
    try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: dir.path)
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: dir.path)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
      withExtendedLifetime(home) {}
    }
    #expect(
      checker().reason(for: InUseSpec(modifiedWithinHours: 24), paths: [dir])
        == "Changed in the last 24 hours")
  }

  @Test func missingPathIsFree() throws {
    let home = try TempHome()
    defer { withExtendedLifetime(home) {} }
    let missing = home.url.appendingPathComponent("nope")
    #expect(checker().reason(for: InUseSpec(modifiedWithinHours: 24), paths: [missing]) == nil)
  }
}
