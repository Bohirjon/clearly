import ClearlyTestSupport
import Foundation
import Testing

@testable import ClearlySystem

struct SizeCalculatorTests {
  @Test func cancelledWalkStopsEarly() async throws {
    let home = try TempHome()
    defer { withExtendedLifetime(home) {} }
    for i in 0..<200 { try home.file("d/f\(i).bin", bytes: 8_000) }
    let url = home.url
    let task = Task {
      while !Task.isCancelled { await Task.yield() }
      return SizeCalculator().measure(url)
    }
    task.cancel()
    let result = await task.value
    #expect(result.bytes < 200 * 8_000 / 2)
    #expect(result.partial)
  }

  @Test func sumsFilesRecursively() throws {
    let home = try TempHome()
    defer { withExtendedLifetime(home) {} }
    try home.file("a/one.bin", bytes: 1_000_000)
    try home.file("a/b/two.bin", bytes: 1_000_000)
    let result = SizeCalculator().measure(home.url)
    #expect(result.bytes >= 2_000_000)
    #expect(!result.partial)
  }

  @Test func doesNotFollowSymlinks() throws {
    let home = try TempHome()
    let outside = try TempHome()
    defer { withExtendedLifetime((home, outside)) {} }
    let big = try outside.file("big.bin", bytes: 5_000_000)
    try home.symlink("dir/link", to: big)
    #expect(SizeCalculator().measure(home.url).bytes < 1_000_000)
  }

  @Test func symlinkPassedDirectlyIsNotFollowed() throws {
    let home = try TempHome()
    let outside = try TempHome()
    defer { withExtendedLifetime((home, outside)) {} }
    let target = try outside.dir("target")
    try outside.file("target/big.bin", bytes: 5_000_000)
    let link = try home.symlink("link", to: target)
    #expect(SizeCalculator().measure(link).bytes < 1_000_000)
  }

  @Test func unreadableSubfolderIsPartial() throws {
    let home = try TempHome()
    defer { withExtendedLifetime(home) {} }
    try home.file("ok.bin", bytes: 1_000)
    let locked = try home.dir("locked")
    try home.file("locked/hidden.bin", bytes: 1_000)
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
    defer {
      try? FileManager.default.setAttributes(
        [.posixPermissions: 0o755], ofItemAtPath: locked.path)
    }
    let result = SizeCalculator().measure(home.url)
    #expect(result.partial)
    #expect(result.bytes > 0)
  }

  @Test func missingPathIsZero() {
    let result = SizeCalculator().measure(URL(fileURLWithPath: "/nonexistent-clearly-\(UUID())"))
    #expect(result.bytes == 0)
    #expect(!result.partial)
  }
}
