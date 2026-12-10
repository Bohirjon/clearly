import Foundation

public enum Diagnostics {
  /// Rule or detector ID, category, safety and size; names and paths left out.
  public static func report(
    findings: [Finding], appVersion: String, osVersion: String, home: URL
  ) -> String {
    let lines =
      ["Clearly \(appVersion)", "macOS \(osVersion)"]
      + findings.enumerated().map { i, f in
        // Text after ":" names a file, device or app, so it becomes an index
        let id = f.id.firstIndex(of: ":").map { "\(f.id[..<$0]):#\(i + 1)" } ?? f.id
        return "\(id)\t\(f.category.rawValue)\t\(f.safety.rawValue)\t\(f.bytes)"
      }
    return lines.joined(separator: "\n").replacingOccurrences(of: home.path, with: "~")
  }
}
