import ClearlySystem
import Foundation

/// Android virtual devices; a running one is kept.
public struct AndroidEmulatorsDetector: Detector {
  public let id = "android-emulators"
  public let area = "Android"

  public init() {}

  public func detect(in ctx: ScanContext) async -> [Finding] {
    let root = ctx.home.appendingPathComponent(".android/avd")
    return AndroidImagesDetector.subdirs(root, ext: "avd").map { avd -> Finding in
      let name = avd.deletingPathExtension().lastPathComponent
      var urls = [avd]
      let ini = root.appendingPathComponent("\(name).ini")
      if FileManager.default.fileExists(atPath: ini.path) { urls.append(ini) }
      let spec = InUseSpec(emulator: name)
      let reason = ctx.inUse.reason(for: spec, paths: urls)
      return Finding(
        id: "android-emulator:\(name)", title: String(localized: "Android emulator \"\(name)\""),
        category: .developer, group: area, safety: reason == nil ? .review : .keep,
        regrowth: .gone, action: .delete,
        explanation: String(localized: "A virtual Android device and its saved data."),
        ifDeleted: String(
          localized: "The emulator and everything saved in it are gone. You can create a new one."),
        paths: urls.map { ctx.measure($0) }, keepReason: reason, inUse: spec)
    }.sorted { $0.id < $1.id }
  }
}
