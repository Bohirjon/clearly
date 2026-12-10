import Foundation
import os

package protocol ProcessRunning: Sendable {
  func run(_ executable: String, _ args: [String], timeout: Duration) async throws -> CommandResult
}

/// Runs an executable directly, never through a shell.
package struct ProcessRunner: ProcessRunning {
  package init() {}

  private static let extraDirs = ["/usr/bin", "/usr/local/bin", "/opt/homebrew/bin"]

  package func run(_ executable: String, _ args: [String], timeout: Duration) async throws
    -> CommandResult
  {
    let url = try Self.resolve(executable)
    let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
    return try await withCheckedThrowingContinuation { cont in
      DispatchQueue.global().async {
        cont.resume(with: Result { try Self.runBlocking(url, args, name: executable, seconds) })
      }
    }
  }

  private static func resolve(_ executable: String) throws -> URL {
    let fm = FileManager.default
    if executable.contains("/") {
      guard executable.hasPrefix("/"), fm.isExecutableFile(atPath: executable) else {
        throw CommandError.notFound(executable)
      }
      return URL(fileURLWithPath: executable)
    }
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    let dirs =
      path.split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
      + extraDirs
    for dir in dirs {
      let candidate = (dir as NSString).appendingPathComponent(executable)
      if fm.isExecutableFile(atPath: candidate) { return URL(fileURLWithPath: candidate) }
    }
    throw CommandError.notFound(executable)
  }

  private static func runBlocking(_ url: URL, _ args: [String], name: String, _ seconds: Double)
    throws -> CommandResult
  {
    let process = Process()
    process.executableURL = url
    process.arguments = args
    process.standardInput = FileHandle.nullDevice
    let outPipe = Pipe()
    let errPipe = Pipe()
    process.standardOutput = outPipe
    process.standardError = errPipe
    let exited = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in exited.signal() }
    let deadline = DispatchTime.now() + seconds
    do { try process.run() } catch { throw CommandError.notFound(name) }

    // Drain both pipes concurrently to avoid deadlock
    let out = OSAllocatedUnfairLock(initialState: Data())
    let err = OSAllocatedUnfairLock(initialState: Data())
    let group = DispatchGroup()
    for (pipe, box) in [(outPipe, out), (errPipe, err)] {
      group.enter()
      DispatchQueue.global().async {
        let data = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
        box.withLock { $0 = data }
        group.leave()
      }
    }
    if exited.wait(timeout: deadline) == .timedOut {
      process.terminate()
      if exited.wait(timeout: .now() + 2) == .timedOut { kill(process.processIdentifier, SIGKILL) }
      throw CommandError.timedOut
    }
    // ponytail: reader threads linger until a grandchild closes the pipes; tree kill needs posix_spawn
    guard group.wait(timeout: deadline) == .success else { throw CommandError.timedOut }
    return CommandResult(
      exitCode: process.terminationStatus,
      stdout: String(decoding: out.withLock { $0 }, as: UTF8.self),
      stderr: String(decoding: err.withLock { $0 }, as: UTF8.self))
  }
}
