import ClearlyCore
import Foundation
import Observation
import os

@MainActor @Observable final class ScanModel {
  var findings: [Finding] = []
  var selection = Selection()
  var progress: (completed: Int, total: Int) = (0, 0)
  var area: String?
  var isScanning = false
  var wasCancelled = false
  var didFail = false
  var scannedAt: Date?

  private var task: Task<Void, Never>?

  static let bigFileThresholdKey = "bigFileThresholdMB"
  static let bigFileDefaultMB = 600

  // Shared by Settings and the scan
  static func clampedBigFileMB(_ mb: Int) -> Int { min(max(mb, 100), 100_000) }

  // Returns the running scan; awaiting it waits for the end
  @discardableResult func start() -> Task<Void, Never> {
    if isScanning, let task { return task }
    findings = []
    selection = Selection()
    progress = (0, 0)
    area = nil
    wasCancelled = false
    didFail = false
    scannedAt = nil
    isScanning = true
    Logger.app.info("Scan started")
    let task = Task { await consume() }
    self.task = task
    return task
  }

  func cancel() {
    guard isScanning else { return }
    wasCancelled = true
    task?.cancel()
  }

  // Scanner work runs off the main actor; only events land here
  private func consume() async {
    do {
      let stored = UserDefaults.standard.object(forKey: Self.bigFileThresholdKey) as? Int
      let mb = Self.clampedBigFileMB(stored ?? Self.bigFileDefaultMB)
      let scanner = try ClearlyCore.Scanner.live(
        home: URL.homeDirectory, bigFileMinBytes: Int64(mb) * 1_048_576)
      for await event in scanner.scan() {
        switch event {
        case .finding(let finding):
          selection.addDefaults(for: finding)
          findings.append(finding)
        case .progress(let completed, let total, let area):
          progress = (completed, total)
          self.area = area
        case .finished:
          if !wasCancelled { scannedAt = .now }
        }
      }
    } catch {
      Logger.app.error("Scan failed: \(error)")
      didFail = true
    }
    isScanning = false
    Logger.app.info(
      "Scan ended: \(self.findings.count) findings, cancelled \(self.wasCancelled)")
  }
}
