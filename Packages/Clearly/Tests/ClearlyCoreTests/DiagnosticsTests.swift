import Foundation
import Testing

@testable import ClearlyCore

private let home = URL(fileURLWithPath: "/Users/alice")

private func finding(_ id: String, bytes: Int64) -> Finding {
  Finding(
    id: id, title: "t", category: .leftovers, group: "G", safety: .review, regrowth: .gone,
    action: .trash, explanation: "e", ifDeleted: "d",
    paths: [MeasuredPath(url: URL(fileURLWithPath: "/Users/alice/x"), bytes: bytes, partial: false)]
  )
}

@Test func diagnosticsNeverContainsHomePath() {
  let report = Diagnostics.report(
    findings: [finding("each:/Users/alice/Library/Foo", bytes: 10)],
    appVersion: "1.0", osVersion: "14.5", home: home)
  #expect(!report.contains("/Users/alice"))
  #expect(!report.contains("Foo"))
}

@Test func diagnosticsLeavesOutNamesButKeepsRuleIDs() {
  let report = Diagnostics.report(
    findings: [
      finding("downloads.old-downloads:/Users/alice/Downloads/Tax return 2026.pdf", bytes: 10),
      finding("ios.backups:/Users/alice/Library/MobileSync/Backup/00008110-ABC", bytes: 20),
      finding("android-emulator:Alice_Pixel", bytes: 30),
      finding("leftovers:com.secret.App", bytes: 40),
    ],
    appVersion: "1.0", osVersion: "14.5", home: home)
  for secret in ["Tax return", "00008110", "Alice_Pixel", "com.secret"] {
    #expect(!report.contains(secret), "\(secret)")
  }
  #expect(
    report.split(separator: "\n").dropFirst(2) == [
      "downloads.old-downloads:#1\tleftovers\treview\t10",
      "ios.backups:#2\tleftovers\treview\t20",
      "android-emulator:#3\tleftovers\treview\t30",
      "leftovers:#4\tleftovers\treview\t40",
    ])
}

@Test func diagnosticsHasVersions() {
  let report = Diagnostics.report(
    findings: [finding("a", bytes: 10), finding("b", bytes: 20)],
    appVersion: "1.2.3", osVersion: "14.5", home: home)
  #expect(
    report == "Clearly 1.2.3\nmacOS 14.5\na\tleftovers\treview\t10\nb\tleftovers\treview\t20")
}
