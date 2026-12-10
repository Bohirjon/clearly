import Foundation

/// Measures allocated size of a path on disk.
public struct SizeCalculator: Sendable {
  public init() {}

  private static let keys: [URLResourceKey] = [
    .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isSymbolicLinkKey,
  ]

  public func measure(_ url: URL) -> (bytes: Int64, partial: Bool) {
    let fm = FileManager.default
    guard let root = try? url.resourceValues(forKeys: Set(Self.keys)) else {
      // Dangling or missing path
      return (0, false)
    }
    // Root link or file: no descent
    if root.isSymbolicLink == true || !isDirectory(url) {
      return (Self.size(of: root), false)
    }
    var partial = false
    var total = Self.size(of: root)
    let enumerator = fm.enumerator(
      at: url, includingPropertiesForKeys: Self.keys, options: [],
      errorHandler: { _, _ in
        partial = true
        return true
      })
    while let item = enumerator?.nextObject() as? URL {
      guard let values = try? item.resourceValues(forKeys: Set(Self.keys)) else {
        partial = true
        continue
      }
      total += Self.size(of: values)
    }
    return (total, partial)
  }

  private func isDirectory(_ url: URL) -> Bool {
    (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
  }

  private static func size(of values: URLResourceValues) -> Int64 {
    Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
  }
}
