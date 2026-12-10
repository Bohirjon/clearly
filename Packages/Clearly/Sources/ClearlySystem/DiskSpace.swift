import Foundation

public enum DiskSpace {
  public static func freeBytes(at url: URL) throws -> Int64 {
    // Fresh URL: resource values are cached per URL
    let values = try URL(fileURLWithPath: url.path).resourceValues(forKeys: [
      .volumeAvailableCapacityForImportantUsageKey
    ])
    return values.volumeAvailableCapacityForImportantUsage ?? 0
  }
}
