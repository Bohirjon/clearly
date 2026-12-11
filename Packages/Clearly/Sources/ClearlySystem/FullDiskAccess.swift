import Foundation

public enum FullDiskAccess {
  // TCC.db opens only with Full Disk Access; newer macOS has no per-user copy
  public static func isGranted(home: URL, root: URL = URL(filePath: "/")) -> Bool {
    let tcc = "Library/Application Support/com.apple.TCC/TCC.db"
    return [root, home].contains { base in
      guard let handle = try? FileHandle(forReadingFrom: base.appending(path: tcc)) else {
        return false
      }
      try? handle.close()
      return true
    }
  }
}
