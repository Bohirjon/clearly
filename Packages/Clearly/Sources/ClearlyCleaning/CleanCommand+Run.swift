import ClearlyCore
import ClearlySystem

extension CleanCommand {
  // Fixed argv; no case touches volumes
  var argv: [String] {
    switch self {
    case .simctlDeleteUnavailable: ["xcrun", "simctl", "delete", "unavailable"]
    case .dockerPruneImages: ["docker", "image", "prune", "-a", "-f"]
    case .dockerPruneBuildCache: ["docker", "builder", "prune", "-a", "-f"]
    }
  }

  func run(with runner: any ProcessRunning) async throws -> CommandResult {
    try await runner.run(argv[0], Array(argv.dropFirst()), timeout: .seconds(30))
  }
}
