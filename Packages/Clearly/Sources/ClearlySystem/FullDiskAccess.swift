import Foundation

public enum FullDiskAccess {
  public static func isGranted(home: URL) -> Bool {
    let tcc = home.appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db")
    guard let handle = try? FileHandle(forReadingFrom: tcc) else { return false }
    try? handle.close()
    return true
  }
}
