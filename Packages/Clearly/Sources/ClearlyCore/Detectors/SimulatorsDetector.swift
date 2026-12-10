import ClearlySystem
import Foundation

/// Simulator devices whose runtime is gone.
public struct SimulatorsDetector: Detector {
  public let id = "simulators"
  public let area = "Simulators"

  public init() {}

  private struct DeviceList: Decodable {
    struct Device: Decodable {
      let udid: String
      let isAvailable: Bool?
    }
    let devices: [String: [Device]]
  }

  public func detect(in ctx: ScanContext) async -> [Finding] {
    guard let result = try? await ctx.queries.run(.simctlListDevices), result.exitCode == 0,
      let list = try? JSONDecoder().decode(DeviceList.self, from: Data(result.stdout.utf8))
    else { return [] }
    let root = ctx.home.appendingPathComponent("Library/Developer/CoreSimulator/Devices")
    var bytes: Int64 = 0
    for device in list.devices.values.joined() where device.isAvailable == false {
      // Skip odd udids
      guard !device.udid.isEmpty, !device.udid.contains("/") else { continue }
      bytes += ctx.measure(root.appendingPathComponent(device.udid)).bytes
    }
    guard bytes > 0 else { return [] }
    return [
      Finding(
        id: "simulators:unavailable", title: String(localized: "Unavailable simulators"),
        category: .developer, group: area, safety: .safe, regrowth: .gone, action: .command,
        commands: [.simctlDeleteUnavailable],
        explanation: String(
          localized: "Simulators whose iOS version is no longer installed."),
        ifDeleted: String(localized: "These simulators and their data are removed."),
        paths: [], commandBytes: bytes)
    ]
  }
}
