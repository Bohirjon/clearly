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
      guard fm.isExecutableFile(atPath: executable) else { throw CommandError.notFound(executable) }
      return URL(fileURLWithPath: executable)
    }
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    let dirs = path.split(separator: ":").map(String.init) + extraDirs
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
    let timedOut = OSAllocatedUnfairLock(initialState: false)
    let timer = DispatchWorkItem {
      timedOut.withLock { $0 = true }
      if process.isRunning { process.terminate() }
    }
    DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: timer)
    process.waitUntilExit()
    timer.cancel()
    group.wait()
    if timedOut.withLock({ $0 }) { throw CommandError.timedOut }
    return CommandResult(
      exitCode: process.terminationStatus,
      stdout: String(decoding: out.withLock { $0 }, as: UTF8.self),
      stderr: String(decoding: err.withLock { $0 }, as: UTF8.self))
  }
}
