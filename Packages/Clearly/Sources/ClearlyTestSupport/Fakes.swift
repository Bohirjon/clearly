import ClearlySystem
import Foundation
import os

/// Responses keyed "exe arg1 arg2"; records calls.
public final class FakeProcessRunner: ProcessRunning, @unchecked Sendable {
  private let responses: [String: Result<CommandResult, CommandError>]
  private let recorded = OSAllocatedUnfairLock(initialState: [String]())

  public init(responses: [String: Result<CommandResult, CommandError>] = [:]) {
    self.responses = responses
  }

  public var calls: [String] { recorded.withLock { $0 } }

  public func run(_ executable: String, _ args: [String], timeout: Duration) async throws
    -> CommandResult
  {
    let key = ([executable] + args).joined(separator: " ")
    recorded.withLock { $0.append(key) }
    guard let response = responses[key] else { throw CommandError.notFound(executable) }
    return try response.get()
  }
}

public struct FakeQueryRunner: QueryRunning {
  private let responses: [SystemQuery: Result<CommandResult, CommandError>]

  public init(responses: [SystemQuery: Result<CommandResult, CommandError>] = [:]) {
    self.responses = responses
  }

  public func run(_ query: SystemQuery) async throws -> CommandResult {
    guard let response = responses[query] else { throw CommandError.notFound("\(query)") }
    return try response.get()
  }
}

public struct FakeProcessList: ProcessListing {
  let bundleIDs: Set<String>
  let executables: Set<String>
  let arguments: [[String]]?

  public init(
    bundleIDs: Set<String> = [], executables: Set<String> = [], arguments: [[String]]? = []
  ) {
    self.bundleIDs = bundleIDs
    self.executables = executables
    self.arguments = arguments
  }

  public func runningBundleIDs() -> Set<String> { bundleIDs }
  public func runningExecutableNames() -> Set<String> { executables }
  public func arguments(ofExecutablesWithPrefix prefix: String) -> [[String]]? { arguments }
}

public struct FakeInstalledApps: InstalledAppsProviding {
  let apps: [InstalledApp]

  public init(apps: [InstalledApp] = []) { self.apps = apps }

  public func installedApps() -> [InstalledApp] { apps }
}

public struct FakeLastOpened: LastOpenedProviding {
  let dates: [String: Date]

  public init(_ dates: [String: Date] = [:]) { self.dates = dates }

  public func lastOpened(_ url: URL) -> Date? { dates[url.path] }
}
