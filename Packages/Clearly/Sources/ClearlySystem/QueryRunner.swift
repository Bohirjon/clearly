import Foundation

/// Closed set of read-only system queries.
public enum SystemQuery: Sendable, Hashable {
  case simctlListDevices
  case dockerSystemDF
  case tmutilListSnapshots

  var argv: [String] {
    switch self {
    case .simctlListDevices: ["xcrun", "simctl", "list", "devices", "-j"]
    case .dockerSystemDF: ["docker", "system", "df", "--format", "{{json .}}"]
    case .tmutilListSnapshots: ["tmutil", "listlocalsnapshots", "/"]
    }
  }
}

public protocol QueryRunning: Sendable {
  func run(_ query: SystemQuery) async throws -> CommandResult
}

public struct QueryRunner: QueryRunning {
  private let runner: any ProcessRunning

  public init() { self.runner = ProcessRunner() }

  package init(runner: some ProcessRunning) { self.runner = runner }

  public func run(_ query: SystemQuery) async throws -> CommandResult {
    let argv = query.argv
    return try await runner.run(argv[0], Array(argv.dropFirst()), timeout: .seconds(30))
  }
}
