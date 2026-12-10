import ClearlyTestSupport
import Foundation
import Testing

@testable import ClearlyCore

struct PathExpanderTests {
  @Test func expandsTilde() throws {
    let home = try TempHome()
    let f = try home.file("a.txt")
    #expect(PathExpander(home: home.url).expand("~/a.txt") == [f])
  }

  @Test func expandsStarInLastComponent() throws {
    let home = try TempHome()
    let a = try home.dir(".android/avd/a.avd")
    let b = try home.dir(".android/avd/b.avd")
    try home.file(".android/avd/a.ini")
    #expect(PathExpander(home: home.url).expand("~/.android/avd/*.avd") == [a, b])
  }

  @Test func expandsStarInMiddleComponent() throws {
    let home = try TempHome()
    let x = try home.dir("Library/Caches/x/Cache")
    let y = try home.dir("Library/Caches/y/Cache")
    try home.dir("Library/Caches/z/Other")
    #expect(PathExpander(home: home.url).expand("~/Library/Caches/*/Cache") == [x, y])
  }

  @Test func handlesSpacesAndBrackets() throws {
    let home = try TempHome()
    let d = try home.dir("Library/Application Support/Comet Apps [1].localized")
    #expect(
      PathExpander(home: home.url).expand("~/Library/Application Support/Comet Apps [1].localized")
        == [d])
  }

  @Test func missingPathReturnsEmpty() throws {
    let home = try TempHome()
    #expect(PathExpander(home: home.url).expand("~/nope/*").isEmpty)
    #expect(PathExpander(home: home.url).expand("~/nope").isEmpty)
  }

  @Test func hiddenOnlyWhenPatternStartsWithDot() throws {
    let home = try TempHome()
    let v = try home.file("v.txt")
    try home.file(".h.txt")
    #expect(PathExpander(home: home.url).expand("~/*.txt") == [v])
  }

  @Test func doesNotDescendThroughSymlinkedDir() throws {
    let home = try TempHome()
    let outside = try TempHome()
    try outside.file("Cache/f")
    try home.symlink("link", to: outside.url)
    let e = PathExpander(home: home.url)
    #expect(e.expand("~/link/Cache").isEmpty)
    #expect(e.expand("~/*/Cache").isEmpty)
  }
}
