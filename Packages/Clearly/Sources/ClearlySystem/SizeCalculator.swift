import Foundation

/// Measures allocated size of a path on disk.
public struct SizeCalculator: Sendable {
  public init() {}

  private static let keys: [URLResourceKey] = [
    .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isSymbolicLinkKey,
  ]
  private static let keySet = Set(keys)

  public func measure(_ url: URL) -> (bytes: Int64, partial: Bool) {
    let fm = FileManager.default
    guard let root = try? url.resourceValues(forKeys: Self.keySet) else {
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
    // Pool per entry keeps memory flat
    var more = true
    while more {
      autoreleasepool {
        // Cancelled: truncated, so partial
        if Task.isCancelled {
          partial = true
          more = false
          return
        }
        guard let item = enumerator?.nextObject() as? URL else {
          more = false
          return
        }
        if let values = try? item.resourceValues(forKeys: Self.keySet) {
          total += Self.size(of: values)
        } else {
          partial = true
        }
      }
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
