import Foundation

enum Formatting {
  static func size(_ bytes: Int64) -> String {
    bytes.formatted(.byteCount(style: .file))
  }

  // Totals: "about 42 GB" / "at least 42 GB"
  static func approx(_ bytes: Int64, partial: Bool) -> String {
    let size = size(bytes)
    return partial ? String(localized: "at least \(size)") : String(localized: "about \(size)")
  }

  // Rows: "42 GB" / "at least 42 GB"
  static func row(_ bytes: Int64, partial: Bool) -> String {
    let size = size(bytes)
    return partial ? String(localized: "at least \(size)") : size
  }
}
