import ClearlyCleaning
import ClearlyCore
import ClearlySystem
import Foundation
import Observation
import os

@MainActor @Observable final class CleanModel {
  var items: [Finding] = []
  var outcomes: [String: CleanOutcome] = [:]
  var report: CleanReport?
  var freedAfterTrash: Int64 = 0
  var isReviewing = false
  var trashEmptied = false

  let home = URL.homeDirectory
  // One instance, so history appends never interleave
  private let cleaner = Cleaner.live(home: .homeDirectory)

  func requestReview() { isReviewing = true }

  // Outcomes arrive in input order
  func clean(_ findings: [Finding]) async {
    items = findings
    outcomes = [:]
    report = nil
    freedAfterTrash = 0
    trashEmptied = false
    Logger.app.info("Cleaning \(findings.count) items")
    let (stream, events) = AsyncStream.makeStream(of: (String, CleanOutcome).self)
    let cleaner = cleaner
    let run = Task {
      let report = await cleaner.clean(findings) { events.yield(($0, $1)) }
      events.finish()
      return report
    }
    for await (id, outcome) in stream { outcomes[id] = outcome }
    let report = await run.value
    outcomes = report.outcomes
    self.report = report
    freedAfterTrash = report.freedBytes
    Logger.app.info("Cleaning done: freed \(report.freedBytes) bytes")
  }

  // Permanently deletes only what this cleanup trashed
  func emptyTrashedItems() async throws {
    guard let report, !trashEmptied else { return }
    let before = try? DiskSpace.freeBytes(at: home)
    defer {
      if let before, let after = try? DiskSpace.freeBytes(at: home) {
        freedAfterTrash += max(0, after - before)
      }
    }
    try await cleaner.emptyFromTrash(report.trashedURLs, cleanupID: report.cleanupID)
    trashEmptied = true
  }

  // Trash-bound findings that were cleaned
  var trashedFindings: [Finding] {
    items.filter {
      if case .cleaned = outcomes[$0.id] { !$0.trashPaths(home: home).isEmpty } else { false }
    }
  }

  // Estimate from the finding sizes, Trash paths only
  var trashedBytes: Int64 {
    trashedFindings.flatMap { $0.trashPaths(home: home) }.reduce(0) { $0 + $1.bytes }
  }
}
