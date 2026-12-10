import Foundation

public enum Diagnostics {
  public static func report(
    findings: [Finding], appVersion: String, osVersion: String, home: URL
  ) -> String {
    let lines =
      ["Clearly \(appVersion)", "macOS \(osVersion)"]
      + findings.map {
        "\($0.id)\t\($0.category.rawValue)\t\($0.safety.rawValue)\t\($0.bytes)"
      }
    return lines.joined(separator: "\n").replacingOccurrences(of: home.path, with: "~")
  }
}
