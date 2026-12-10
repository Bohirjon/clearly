import AppKit
import ClearlyCore
import ClearlySystem
import Observation
import os

extension Logger {
  static let app = Logger(subsystem: "app.clearly", category: "app")
}

struct DiskInfo: Equatable {
  var name: String
  var totalBytes: Int64
  var freeBytes: Int64

  var usedBytes: Int64 { max(0, totalBytes - freeBytes) }
}

@MainActor @Observable final class AppModel {
  enum Phase { case onboarding, idle, scanning, results, cleaning, done }
  enum Route: Hashable { case history }

  static let fullDiskAccessSettings = URL(
    string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
  private static let seenOnboardingKey = "hasSeenOnboarding"

  var phase: Phase
  var path: [Route] = []
  var hasFullDiskAccess = false
  var disk = DiskInfo(name: "", totalBytes: 0, freeBytes: 0)

  let scan = ScanModel()
  let clean = CleanModel()
  let history = HistoryModel()

  init() {
    phase = UserDefaults.standard.bool(forKey: Self.seenOnboardingKey) ? .idle : .onboarding
    refreshAccess()
    refreshDisk()
    Task { await history.reload() }
  }

  // Granting access ends onboarding
  func refreshAccess() {
    hasFullDiskAccess = FullDiskAccess.isGranted(home: URL.homeDirectory)
    if hasFullDiskAccess && phase == .onboarding { finishOnboarding() }
  }

  func refreshDisk() {
    let root = URL(filePath: "/")
    do {
      let values = try root.resourceValues(forKeys: [
        .volumeLocalizedNameKey, .volumeTotalCapacityKey,
      ])
      disk = DiskInfo(
        name: values.volumeLocalizedName ?? "",
        totalBytes: Int64(values.volumeTotalCapacity ?? 0),
        freeBytes: try DiskSpace.freeBytes(at: root))
    } catch {
      Logger.app.error("Disk info failed: \(error)")
    }
  }

  func finishOnboarding() {
    UserDefaults.standard.set(true, forKey: Self.seenOnboardingKey)
    phase = .idle
  }

  func openFullDiskAccessSettings() {
    NSWorkspace.shared.open(Self.fullDiskAccessSettings)
  }

  func startScan() {
    phase = .scanning
    let run = scan.start()
    Task {
      await run.value
      if phase == .scanning { phase = .results }
    }
  }

  // What the confirm sheet lists is exactly what gets cleaned
  var selectedFindings: [Finding] {
    scan.findings.filter { scan.selection.ids.contains($0.id) }.sorted { $0.bytes > $1.bytes }
  }

  static let appVersion =
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

  // Last scan's findings, names and paths left out
  func copyDiagnostics() {
    let os = ProcessInfo.processInfo.operatingSystemVersion
    var text = Diagnostics.report(
      findings: scan.findings, appVersion: Self.appVersion,
      osVersion: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
      home: URL.homeDirectory)
    if scan.findings.isEmpty && scan.scannedAt == nil { text += "\nNo scan yet" }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
  }

  func startClean() {
    guard phase == .results, !scan.isScanning else { return }
    let findings = selectedFindings
    clean.isReviewing = false
    phase = .cleaning
    Task {
      await clean.clean(findings)
      refreshDisk()
      await history.reload()
      phase = .done
    }
  }
}
