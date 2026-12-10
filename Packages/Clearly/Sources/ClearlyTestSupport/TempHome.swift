import Foundation

/// Temp-dir fixture standing in for a home directory.
public final class TempHome: @unchecked Sendable {
  public let url: URL

  public init() throws {
    let base = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
    url = base.appendingPathComponent("clearly-test-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  }

  deinit { try? FileManager.default.removeItem(at: url) }

  @discardableResult
  public func file(_ rel: String, bytes: Int = 0, modified: Date? = nil) throws -> URL {
    let target = url.appendingPathComponent(rel)
    try FileManager.default.createDirectory(
      at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(count: bytes).write(to: target)
    if let modified {
      try FileManager.default.setAttributes(
        [.modificationDate: modified], ofItemAtPath: target.path)
    }
    return target
  }

  @discardableResult
  public func dir(_ rel: String) throws -> URL {
    let target = url.appendingPathComponent(rel, isDirectory: true)
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
    return target
  }

  @discardableResult
  public func symlink(_ rel: String, to destination: URL) throws -> URL {
    let link = url.appendingPathComponent(rel)
    try FileManager.default.createDirectory(
      at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: destination)
    return link
  }
}
