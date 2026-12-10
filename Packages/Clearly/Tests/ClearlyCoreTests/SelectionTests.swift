import Foundation
import Testing

@testable import ClearlyCore

private let home = URL(fileURLWithPath: "/Users/alice")

private func finding(
  _ id: String, safety: Safety = .safe, action: ActionKind = .delete,
  paths: [(String, Int64)] = [("/Users/alice/x", 100)], commandBytes: Int64 = 0,
  infoOnly: Bool = false
) -> Finding {
  Finding(
    id: id, title: id, category: .caches, group: "G", safety: safety, regrowth: .gone,
    action: action, explanation: "e", ifDeleted: "d",
    paths: paths.map { MeasuredPath(url: URL(fileURLWithPath: $0.0), bytes: $0.1, partial: false) },
    commandBytes: commandBytes, isInfoOnly: infoOnly)
}

@Test func safeIsPreselected() {
  var s = Selection()
  s.addDefaults(for: finding("a"))
  #expect(s.ids == ["a"])
}

@Test func reviewIsNot() {
  var s = Selection()
  s.addDefaults(for: finding("a", safety: .review))
  #expect(s.ids.isEmpty)
}

@Test func keepCannotBeToggled() {
  var s = Selection()
  let f = finding("a", safety: .keep)
  s.addDefaults(for: f)
  s.toggle(f)
  #expect(s.ids.isEmpty)
  #expect(!s.isSelectable(f))
}

@Test func infoOnlyCannotBeToggled() {
  var s = Selection()
  let f = finding("a", infoOnly: true)
  s.addDefaults(for: f)
  s.toggle(f)
  #expect(s.ids.isEmpty)
  #expect(!s.isSelectable(f))
}

@Test func reviewCanBeToggledOnAndOff() {
  var s = Selection()
  let f = finding("a", safety: .review)
  s.toggle(f)
  #expect(s.ids == ["a"])
  s.toggle(f)
  #expect(s.ids.isEmpty)
}

@Test func totalsOnlySelected() {
  var s = Selection()
  let a = finding("a", paths: [("/Users/alice/a", 100), ("/Users/alice/b", 50)])
  let b = finding("b", paths: [], commandBytes: 30)
  let c = finding("c", safety: .review)
  s.addDefaults(for: a)
  s.addDefaults(for: b)
  s.addDefaults(for: c)
  #expect(s.totalBytes(in: [a, b, c]) == 180)
}

@Test func trashBytesCountsTrashActions() {
  var s = Selection()
  let t = finding("t", action: .trash, paths: [("/Users/alice/Documents/x", 70)])
  let d = finding("d", action: .delete)
  s.addDefaults(for: t)
  s.addDefaults(for: d)
  #expect(s.trashBytes(in: [t, d], home: home) == 70)
}

@Test func trashBytesExcludesLeftoverCaches() {
  var s = Selection()
  let f = finding(
    "l", action: .trash,
    paths: [
      ("/Users/alice/Library/Caches/x", 500),
      ("/Users/alice/Library/Preferences/x.plist", 5),
    ])
  s.addDefaults(for: f)
  #expect(s.trashBytes(in: [f], home: home) == 5)
  #expect(f.trashPaths(home: home).map(\.bytes) == [5])
}

@Test func cachesPrefixIsComponentBased() {
  let f = finding(
    "l", action: .trash,
    paths: [
      ("/Users/alice/Library/CachesX/y", 9),
      ("/Users/alice/Library/Caches", 4),
    ])
  #expect(f.trashPaths(home: home).map(\.bytes) == [9])
}

@Test func trashPathsEmptyForNonTrash() {
  #expect(finding("d", action: .delete).trashPaths(home: home).isEmpty)
}
