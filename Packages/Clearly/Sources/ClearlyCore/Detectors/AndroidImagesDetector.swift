import ClearlySystem
import Foundation

/// Android system images no emulator uses.
public struct AndroidImagesDetector: Detector {
  public let id = "android-images"
  public let area = "Android"

  public init() {}

  public func detect(in ctx: ScanContext) async -> [Finding] {
    let images = ctx.home.appendingPathComponent("Library/Android/sdk/system-images")
    guard let referenced = Self.referencedImages(home: ctx.home) else { return [] }
    var found: [Finding] = []
    for api in Self.subdirs(images) {
      for tag in Self.subdirs(api) {
        let key = "\(api.lastPathComponent)/\(tag.lastPathComponent)"
        if referenced.contains(key) { continue }
        found.append(
          Finding(
            id: "android-image:\(key)",
            title: String(
              localized: "Android system image \(api.lastPathComponent) (\(tag.lastPathComponent))"),
            category: .developer, group: area, safety: .review, regrowth: .redownloads,
            action: .delete,
            explanation: String(localized: "No Android emulator on this Mac uses this image."),
            ifDeleted: String(
              localized:
                "Android Studio downloads it again if you create an emulator that needs it."
            ),
            paths: [ctx.measure(tag)]))
      }
    }
    return found.sorted { $0.id < $1.id }
  }

  // Nil when any AVD config can't be read
  private static func referencedImages(home: URL) -> Set<String>? {
    var result: Set<String> = []
    for avd in subdirs(home.appendingPathComponent(".android/avd"), ext: "avd") {
      guard
        let text = try? String(
          contentsOf: avd.appendingPathComponent("config.ini"), encoding: .utf8)
      else { return nil }
      for line in text.split(whereSeparator: \.isNewline) {
        let parts = line.split(separator: "=", maxSplits: 1).map {
          $0.trimmingCharacters(in: .whitespaces)
        }
        guard parts.count == 2, parts[0] == "image.sysdir.1" else { continue }
        let comps = parts[1].replacingOccurrences(of: "\\", with: "/").split(separator: "/")
        if comps.count >= 3, comps[0] == "system-images" {
          result.insert("\(comps[1])/\(comps[2])")
        }
      }
    }
    return result
  }

  static func subdirs(_ url: URL, ext: String? = nil) -> [URL] {
    let entries =
      (try? FileManager.default.contentsOfDirectory(
        at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]))
      ?? []
    return entries.filter {
      (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        && (ext == nil || $0.pathExtension == ext)
    }
  }
}
