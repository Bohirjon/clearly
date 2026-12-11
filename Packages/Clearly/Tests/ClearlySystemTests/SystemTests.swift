import ClearlyTestSupport
import Foundation
import Testing

@testable import ClearlySystem

@Suite struct SystemTests {
  @Test func spotlightLastOpenedIsNilForUnindexedPath() {
    let url = URL(fileURLWithPath: "/nonexistent/clearly-\(UUID().uuidString)")
    #expect(SpotlightLastOpened().lastOpened(url) == nil)
  }

  @Test func runnerReturnsOutput() async throws {
    let result = try await ProcessRunner().run("/bin/echo", ["a b"], timeout: .seconds(5))
    #expect(result == CommandResult(exitCode: 0, stdout: "a b\n", stderr: ""))
  }

  private func timedOut(_ exe: String, _ args: [String]) async -> Duration {
    let clock = ContinuousClock()
    let start = clock.now
    await #expect(throws: CommandError.timedOut) {
      try await ProcessRunner().run(exe, args, timeout: .milliseconds(300))
    }
    return clock.now - start
  }

  @Test func runnerTimesOut() async {
    #expect(await timedOut("/bin/sleep", ["5"]) < .seconds(2))
  }

  @Test func runnerTimesOutWhenGrandchildHoldsPipes() async {
    #expect(await timedOut("/bin/sh", ["-c", "/bin/sleep 5 & exit 0"]) < .seconds(4))
  }

  @Test func runnerKillsChildIgnoringTerm() async {
    #expect(await timedOut("/bin/sh", ["-c", "trap '' TERM; /bin/sleep 5"]) < .seconds(4))
  }

  @Test func runnerRejectsRelativeExecutable() async {
    await #expect(throws: CommandError.notFound("bin/echo")) {
      try await ProcessRunner().run("bin/echo", [], timeout: .seconds(1))
    }
  }

  @Test func runnerNotFound() async {
    await #expect(throws: CommandError.notFound("no-such-tool-xyz")) {
      try await ProcessRunner().run("no-such-tool-xyz", [], timeout: .seconds(1))
    }
  }

  @Test func runnerHandlesLargeOutput() async throws {
    let result = try await ProcessRunner().run(
      "/usr/bin/head", ["-c", "500000", "/dev/zero"], timeout: .seconds(10))
    #expect(result.stdout.utf8.count == 500_000)
  }

  @Test func queryRunnerUsesFixedArgv() async throws {
    let fake = FakeProcessRunner(
      responses: [
        "xcrun simctl list devices -j": .success(
          CommandResult(exitCode: 0, stdout: "{}", stderr: ""))
      ])
    let result = try await QueryRunner(runner: fake).run(.simctlListDevices)
    #expect(result.stdout == "{}")
    #expect(fake.calls == ["xcrun simctl list devices -j"])
  }

  @Test func installedAppsReadsInfoPlist() throws {
    let home = try TempHome()
    try withExtendedLifetime(home) {
      try makeApp(home, "Apps/Foo.app", id: "com.example.foo", name: "Foo", exe: "FooBin")
      try makeApp(home, "Apps/Safari.app", id: "com.apple.Safari", name: "Safari", exe: "Safari")
      let apps = SystemInstalledApps(roots: [home.url.appendingPathComponent("Apps")])
        .installedApps().sorted { $0.fileName < $1.fileName }
      #expect(apps.map(\.bundleID) == ["com.example.foo", "com.apple.Safari"])
      #expect(apps[0].bundleName == "Foo")
      #expect(apps[0].executable == "FooBin")
      #expect(apps[0].fileName == "Foo.app")
      #expect(apps[0].ownedByCurrentUser)
      #expect(!apps[0].isApple)
      #expect(apps[1].isApple)
    }
  }

  @Test func installedAppsScansOneSubfolderLevel() throws {
    let home = try TempHome()
    try withExtendedLifetime(home) {
      try makeApp(home, "Apps/Suite/Inner.app", id: "com.example.inner", name: "Inner", exe: "I")
      try makeApp(
        home, "Apps/Suite/Deeper/Deep.app", id: "com.example.deep", name: "Deep", exe: "D")
      let apps = SystemInstalledApps(roots: [home.url.appendingPathComponent("Apps")])
        .installedApps()
      #expect(apps.map(\.bundleID) == ["com.example.inner"])
    }
  }

  @Test func installedAppsReadsEmbeddedBundleIDs() throws {
    let home = try TempHome()
    try withExtendedLifetime(home) {
      try makeApp(home, "Apps/Foo.app", id: "com.example.foo", name: "Foo", exe: "F")
      try makeApp(
        home, "Apps/Foo.app/Contents/XPCServices/Helper.xpc", id: "org.example.helper",
        name: "H", exe: "H")
      let apps = SystemInstalledApps(roots: [home.url.appendingPathComponent("Apps")])
        .installedApps()
      #expect(apps.first?.embeddedBundleIDs == ["org.example.helper"])
    }
  }

  @Test func installedAppsFallsBackToFileDates() throws {
    let home = try TempHome()
    try withExtendedLifetime(home) {
      try makeApp(home, "Apps/Foo.app", id: "com.example.foo", name: "Foo", exe: "F")
      let recent = Date().addingTimeInterval(-200 * 86_400)
      try FileManager.default.setAttributes(
        [.modificationDate: recent],
        ofItemAtPath: home.url.appendingPathComponent("Apps/Foo.app").path)
      let apps = SystemInstalledApps(roots: [home.url.appendingPathComponent("Apps")])
        .installedApps()
      let used = try #require(apps.first?.lastUsed)
      #expect(used >= recent.addingTimeInterval(-5))
      #expect(used <= Date().addingTimeInterval(5))
    }
  }

  @Test func lastUsedFallsBackToLaterFileDate() {
    let old = Date(timeIntervalSince1970: 1000)
    let new = Date(timeIntervalSince1970: 2000)
    #expect(SystemInstalledApps.lastUsed(spotlight: nil, accessed: old, modified: new) == new)
    #expect(SystemInstalledApps.lastUsed(spotlight: nil, accessed: new, modified: old) == new)
    #expect(SystemInstalledApps.lastUsed(spotlight: nil, accessed: nil, modified: old) == old)
  }

  @Test func lastUsedPrefersSpotlight() {
    let old = Date(timeIntervalSince1970: 1000)
    let new = Date(timeIntervalSince1970: 2000)
    #expect(SystemInstalledApps.lastUsed(spotlight: old, accessed: new, modified: new) == old)
  }

  @Test func lastUsedNilWhenNothingKnown() {
    #expect(SystemInstalledApps.lastUsed(spotlight: nil, accessed: nil, modified: nil) == nil)
  }

  @Test func diskSpaceIsPositive() throws {
    #expect(try DiskSpace.freeBytes(at: URL(fileURLWithPath: "/")) > 0)
  }

  // Same URL twice must not return a cached value
  @Test func freeBytesSeesNewFileOnSameURL() throws {
    let home = try TempHome()
    let before = try DiskSpace.freeBytes(at: home.url)
    let file = home.url.appendingPathComponent("blob")
    FileManager.default.createFile(atPath: file.path, contents: nil)
    let handle = try FileHandle(forWritingTo: file)
    var chunk = Data(count: 16 << 20)
    for _ in 0..<16 {
      chunk.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
      try handle.write(contentsOf: chunk)
    }
    try handle.synchronize()
    try handle.close()
    let after = try DiskSpace.freeBytes(at: home.url)
    #expect(before - after > 64 << 20)
  }

  @Test func fullDiskAccessFalseWithoutTCC() throws {
    let home = try TempHome()
    withExtendedLifetime(home) {
      #expect(!FullDiskAccess.isGranted(home: home.url, root: home.url.appending(path: "root")))
    }
  }

  @Test func fullDiskAccessSeesSystemTCCWithoutUserTCC() throws {
    let home = try TempHome()
    _ = try home.file("root/Library/Application Support/com.apple.TCC/TCC.db", bytes: 1)
    withExtendedLifetime(home) {
      #expect(FullDiskAccess.isGranted(home: home.url, root: home.url.appending(path: "root")))
    }
  }

  @Test func processListSeesSelf() {
    let list = SystemProcessList()
    #expect(!list.runningExecutableNames().isEmpty)
    #expect(list.arguments(ofExecutablesWithPrefix: "no-such-proc-xyz") == [])
  }

  private func makeApp(_ home: TempHome, _ rel: String, id: String, name: String, exe: String)
    throws
  {
    let plist: [String: String] = [
      "CFBundleIdentifier": id, "CFBundleName": name, "CFBundleExecutable": exe,
    ]
    let data = try PropertyListSerialization.data(
      fromPropertyList: plist, format: .xml, options: 0)
    let target = try home.dir(rel + "/Contents").appendingPathComponent("Info.plist")
    try data.write(to: target)
  }
}
