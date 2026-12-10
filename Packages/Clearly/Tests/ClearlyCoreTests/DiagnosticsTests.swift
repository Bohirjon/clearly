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
  #expect(report.contains("~/Library/Foo"))
}

@Test func diagnosticsHasVersions() {
  let report = Diagnostics.report(
    findings: [finding("a", bytes: 10), finding("b", bytes: 20)],
    appVersion: "1.2.3", osVersion: "14.5", home: home)
  #expect(
    report == "Clearly 1.2.3\nmacOS 14.5\na\tleftovers\treview\t10\nb\tleftovers\treview\t20")
}
