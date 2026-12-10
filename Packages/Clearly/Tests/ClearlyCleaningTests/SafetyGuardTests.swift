import ClearlyCore
import ClearlyTestSupport
import Foundation
import Testing

@testable import ClearlyCleaning

struct SafetyGuardTests {
  let home: TempHome
  // Stand-in for /Applications
  let apps: TempHome

  init() throws {
    home = try TempHome()
    apps = try TempHome()
  }

  private var safety: SafetyGuard { SafetyGuard(home: home.url, applications: apps.url) }

  private func url(_ rel: String) -> URL { home.url.appending(path: rel) }

  @Test func rejectsHome() {
    #expect(throws: SafetyViolation.protected) { try safety.check(home.url, action: .delete) }
    #expect(throws: SafetyViolation.protected) {
      try safety.check(url("Library/.."), action: .trash)
    }
  }

  @Test func rejectsProtectedAndAncestors() {
    let protected = [
      "Library", "Documents", "Desktop", "Downloads", "Pictures", "Movies", "Music",
      "Library/Application Support", "Library/Caches", "Library/Containers",
      "Library/Group Containers", "Library/Mobile Documents", "Library/Caches/",
      "library/caches", "Library/Caches/x/..",
    ]
    for rel in protected {
      #expect(throws: SafetyViolation.protected, "\(rel)") {
        try safety.check(url(rel), action: .delete)
      }
    }
    // Ancestors of home are ancestors of every protected path
    #expect(throws: SafetyViolation.protected) {
      try safety.check(home.url.deletingLastPathComponent(), action: .delete)
    }
    #expect(throws: SafetyViolation.protected) {
      try safety.check(URL(filePath: "/"), action: .delete)
    }
  }

  @Test func allowsCacheChild() throws {
    try safety.check(url("Library/Caches/com.google.Chrome"), action: .delete)
    try safety.check(url("Downloads/old.dmg"), action: .trash)
    try safety.check(url(".Trash"), action: .delete)
  }

  @Test func rejectsDotSegments() {
    for rel in [
      "Library/Caches/A/../B", "Library/Caches/./A", "Library/Caches/link/../x", "../sibling",
    ] {
      #expect(throws: SafetyViolation.protected, "\(rel)") {
        try safety.check(url(rel), action: .delete)
      }
    }
  }

  @Test func rejectsOutsideHome() {
    for path in ["/tmp/x", "/Library/Caches/x", "/Applications/Foo.app"] {
      #expect(throws: SafetyViolation.outsideHome, "\(path)") {
        try safety.check(URL(filePath: path), action: .delete)
      }
    }
  }

  @Test func rejectsAppleItem() {
    let paths = [
      "Library/Caches/com.apple.Safari", "Library/Caches/com.apple.Safari/sub",
      "Library/Group Containers/group.com.apple.notes/x", "Library/Caches/COM.APPLE.x",
    ]
    for rel in paths {
      #expect(throws: SafetyViolation.appleItem, "\(rel)") {
        try safety.check(url(rel), action: .delete)
      }
    }
  }

  @Test func allowsUserOwnedTopLevelAppTrash() throws {
    let app = try apps.dir("Foo.app")
    try safety.check(app, action: .trash)
  }

  @Test func rejectsAppDelete() throws {
    let app = try apps.dir("Foo.app")
    #expect(throws: SafetyViolation.outsideHome) { try safety.check(app, action: .delete) }
  }

  @Test func rejectsNestedAppInApplications() throws {
    for rel in ["Utilities/Foo.app", "Foo.app/Contents", "Bar.app/Contents/Helper.app"] {
      let nested = try apps.dir(rel)
      #expect(throws: SafetyViolation.outsideHome, "\(rel)") {
        try safety.check(nested, action: .trash)
      }
    }
    // Not an app bundle
    let plain = try apps.dir("Foo")
    #expect(throws: SafetyViolation.outsideHome) { try safety.check(plain, action: .trash) }
  }

  @Test func rejectsRootOwnedApp() throws {
    let app = try apps.dir("Foo.app")
    let rootGuard = SafetyGuard(home: home.url, applications: apps.url, currentUID: 0)
    #expect(throws: SafetyViolation.notUserOwnedApp) { try rootGuard.check(app, action: .trash) }
    // Missing app has no owner
    #expect(throws: SafetyViolation.notUserOwnedApp) {
      try safety.check(apps.url.appending(path: "Gone.app"), action: .trash)
    }
  }
}
