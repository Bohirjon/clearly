import Foundation

public protocol Detector: Sendable {
  var id: String { get }
  var area: String { get }
  func detect(in ctx: ScanContext) async -> [Finding]
}

public enum Detectors {
  public static func all() -> [any Detector] {
    [
      AppLeftoversDetector(), UnusedAppsDetector(), AndroidImagesDetector(),
      AndroidEmulatorsDetector(), JetBrainsVersionsDetector(),
      SimulatorsDetector(), DockerDetector(), SystemDataDetector(), HomeFilesDetector(),
    ]
  }
}
