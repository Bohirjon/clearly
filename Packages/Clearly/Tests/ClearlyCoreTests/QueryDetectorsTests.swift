import ClearlySystem
import ClearlyTestSupport
import Foundation
import Testing

@testable import ClearlyCore

struct QueryDetectorsTests {
  private func ctx(
    _ home: TempHome, _ responses: [SystemQuery: Result<CommandResult, CommandError>]
  )
    -> ScanContext
  {
    ScanContext(
      home: home.url, processes: FakeProcessList(), apps: FakeInstalledApps(apps: []),
      queries: FakeQueryRunner(responses: responses),
      now: Date(timeIntervalSince1970: 1_800_000_000))
  }

  private func ok(_ out: String) -> Result<CommandResult, CommandError> {
    .success(CommandResult(exitCode: 0, stdout: out, stderr: ""))
  }

  @Test func simulatorsSumsUnavailableOnly() async throws {
    let home = try TempHome()
    let dev = "Library/Developer/CoreSimulator/Devices"
    try home.file("\(dev)/AAA/data.bin", bytes: 4096)
    try home.file("\(dev)/BBB/data.bin", bytes: 1_000_000)
    let json = """
      {"devices": {"iOS-17": [{"udid": "AAA", "isAvailable": false}, {"udid": "BBB", "isAvailable": true}]}}
      """
    let found = await SimulatorsDetector().detect(in: ctx(home, [.simctlListDevices: ok(json)]))
    withExtendedLifetime(home) {
      #expect(found.count == 1)
      #expect(found[0].id == "simulators:unavailable")
      #expect(found[0].safety == .safe)
      #expect(found[0].regrowth == .gone)
      #expect(found[0].action == .command)
      #expect(found[0].commands == [.simctlDeleteUnavailable])
      #expect(found[0].commandBytes >= 4096)
      #expect(found[0].commandBytes < 1_000_000)
    }
  }

  @Test func simulatorsMissingXcrunProducesNothing() async throws {
    let home = try TempHome()
    let none = await SimulatorsDetector().detect(in: ctx(home, [:]))
    let bad = await SimulatorsDetector().detect(in: ctx(home, [.simctlListDevices: ok("nope")]))
    withExtendedLifetime(home) {
      #expect(none.isEmpty)
      #expect(bad.isEmpty)
    }
  }

  @Test func dockerParsesReclaimable() async throws {
    let home = try TempHome()
    let out = """
      {"Type":"Images","Reclaimable":"977.6MB (41%)"}
      {"Type":"Containers","Reclaimable":"5GB"}
      {"Type":"Build Cache","Reclaimable":"2.179GB"}
      """
    let found = await DockerDetector().detect(in: ctx(home, [.dockerSystemDF: ok(out)]))
    withExtendedLifetime(home) {
      #expect(found.count == 1)
      #expect(found[0].id == "docker:prune")
      #expect(found[0].safety == .review)
      #expect(found[0].regrowth == .redownloads)
      #expect(found[0].action == .command)
      #expect(found[0].commands == [.dockerPruneImages, .dockerPruneBuildCache])
      #expect(found[0].commandBytes == 977_600_000 + 2_179_000_000)
    }
  }

  @Test func dockerDaemonDownIsInfo() async throws {
    let home = try TempHome()
    let down = Result<CommandResult, CommandError>.success(
      CommandResult(exitCode: 1, stdout: "", stderr: "Cannot connect"))
    let a = await DockerDetector().detect(in: ctx(home, [.dockerSystemDF: down]))
    let b = await DockerDetector().detect(in: ctx(home, [.dockerSystemDF: .failure(.timedOut)]))
    let c = await DockerDetector().detect(in: ctx(home, [:]))
    withExtendedLifetime(home) {
      for f in [a, b] {
        #expect(f.count == 1)
        #expect(f[0].id == "docker:not-running")
        #expect(f[0].isInfoOnly)
        #expect(f[0].category == .developer)
        #expect(f[0].title == "Docker isn’t running")
        #expect(f[0].explanation == "Open Docker to measure its disk use.")
      }
      #expect(c.isEmpty)
    }
  }

  @Test func systemDataCountsSnapshots() async throws {
    let home = try TempHome()
    let out = """
      Snapshots for disk /:
      com.apple.TimeMachine.2026-12-01-101010.local
      com.apple.TimeMachine.2026-12-02-101010.local
      """
    let found = await SystemDataDetector().detect(in: ctx(home, [.tmutilListSnapshots: ok(out)]))
    let none = await SystemDataDetector().detect(in: ctx(home, [.tmutilListSnapshots: ok("")]))
    withExtendedLifetime(home) {
      let snap = found.first { $0.id == "system-data:snapshots" }
      #expect(snap?.title == "Local Time Machine snapshots")
      #expect(snap?.isInfoOnly == true)
      #expect(snap?.category == .system)
      #expect(snap?.explanation == "macOS removes these automatically when space runs low.")
      #expect(!none.contains { $0.id == "system-data:snapshots" })
    }
  }

  @Test func registered() {
    let ids = Detectors.all().map(\.id)
    #expect(ids.contains("simulators") && ids.contains("docker") && ids.contains("system-data"))
  }
}
