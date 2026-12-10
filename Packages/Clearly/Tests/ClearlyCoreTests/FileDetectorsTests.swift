import ClearlySystem
import ClearlyTestSupport
import Foundation
import Testing

@testable import ClearlyCore

struct FileDetectorsTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  private func ctx(
    _ home: TempHome, apps: [InstalledApp] = [], arguments: [[String]]? = []
  ) -> ScanContext {
    ScanContext(
      home: home.url, processes: FakeProcessList(arguments: arguments),
      apps: FakeInstalledApps(apps: apps), queries: FakeQueryRunner(), now: now)
  }

  private func app(_ name: String) -> InstalledApp {
    InstalledApp(
      url: URL(fileURLWithPath: "/Applications/\(name).app"), bundleID: "com.x.\(name)",
      fileName: "\(name).app", bundleName: name)
  }

  @Test func androidFlagsUnreferencedImage() async throws {
    let home = try TempHome()
    let sdk = "Library/Android/sdk/system-images"
    try home.file("\(sdk)/android-34/google_apis/arm64-v8a/system.img", bytes: 100)
    try home.file("\(sdk)/android-33/google_apis/arm64-v8a/system.img", bytes: 100)
    try home.dir(".android/avd/Pixel.avd")
    try "image.sysdir.1 = system-images\\android-34\\google_apis\\arm64-v8a\\\n".write(
      to: home.url.appendingPathComponent(".android/avd/Pixel.avd/config.ini"), atomically: true,
      encoding: .utf8)
    let found = await AndroidImagesDetector().detect(in: ctx(home))
    withExtendedLifetime(home) {
      #expect(found.count == 1)
      #expect(found[0].id == "android-image:android-33/google_apis")
      #expect(found[0].title == "Android system image android-33 (google_apis)")
      #expect(found[0].category == .developer)
      #expect(found[0].group == "Android")
      #expect(found[0].safety == .review)
      #expect(found[0].regrowth == .redownloads)
      #expect(found[0].action == .delete)
      #expect(found[0].bytes > 0)
    }
  }

  @Test func androidUnreadableConfigEmitsNothing() async throws {
    let home = try TempHome()
    try home.file("Library/Android/sdk/system-images/android-33/google_apis/a/system.img", bytes: 5)
    try home.dir(".android/avd/Broken.avd")
    let found = await AndroidImagesDetector().detect(in: ctx(home))
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func androidNoSDKNoFindings() async throws {
    let home = try TempHome()
    let found = await AndroidImagesDetector().detect(in: ctx(home))
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }

  @Test func emulatorIncludesIniFile() async throws {
    let home = try TempHome()
    try home.file(".android/avd/Pixel_8.avd/userdata.img", bytes: 100)
    try home.file(".android/avd/Pixel_8.ini", bytes: 10)
    try home.file(".android/avd/Solo.avd/userdata.img", bytes: 100)
    let found = await AndroidEmulatorsDetector().detect(in: ctx(home))
    withExtendedLifetime(home) {
      #expect(found.map(\.id) == ["android-emulator:Pixel_8", "android-emulator:Solo"])
      #expect(found[0].title == "Android emulator \"Pixel_8\"")
      #expect(found[0].paths.map(\.url.lastPathComponent) == ["Pixel_8.avd", "Pixel_8.ini"])
      #expect(found[1].paths.map(\.url.lastPathComponent) == ["Solo.avd"])
      #expect(found[0].regrowth == .gone)
      #expect(found[0].action == .delete)
      #expect(found[0].inUse.emulator == "Pixel_8")
    }
  }

  @Test func runningEmulatorIsKeepOthersReview() async throws {
    let home = try TempHome()
    try home.file(".android/avd/Pixel_8.avd/userdata.img", bytes: 100)
    try home.file(".android/avd/Pixel_7a.avd/userdata.img", bytes: 100)
    let c = ctx(home, arguments: [["qemu-system-aarch64", "-avd", "Pixel_8"]])
    let found = await AndroidEmulatorsDetector().detect(in: c)
    withExtendedLifetime(home) {
      let byID = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0) })
      #expect(byID["android-emulator:Pixel_8"]?.safety == .keep)
      #expect(byID["android-emulator:Pixel_8"]?.keepReason == "Emulator \"Pixel_8\" is running")
      #expect(byID["android-emulator:Pixel_7a"]?.safety == .review)
    }
  }

  @Test func jetbrainsKeepsNewestOfInstalled() async throws {
    let home = try TempHome()
    let base = "Library/Application Support/JetBrains"
    for v in ["Rider2025.3", "Rider2026.1", "Rider2026.10", "IntelliJIdea2025.1"] {
      try home.file("\(base)/\(v)/options/a.xml", bytes: 10)
    }
    let found = await JetBrainsVersionsDetector().detect(
      in: ctx(home, apps: [app("Rider"), app("IntelliJ IDEA")]))
    withExtendedLifetime(home) {
      #expect(found.map(\.id) == ["jetbrains:Rider2025.3", "jetbrains:Rider2026.1"])
      #expect(found[0].title == "Rider 2025.3 settings")
      #expect(found[0].group == "JetBrains")
      #expect(found[0].safety == .review)
      #expect(found[0].regrowth == .gone)
      #expect(found[0].action == .delete)
    }
  }

  private func age(_ home: TempHome, _ rel: String, days: Double) throws {
    try FileManager.default.setAttributes(
      [.modificationDate: now.addingTimeInterval(-days * 86_400)],
      ofItemAtPath: home.url.appendingPathComponent(rel).path)
  }

  @Test func jetbrainsIdeaAliasCountsAsInstalled() async throws {
    let home = try TempHome()
    let base = "Library/Application Support/JetBrains"
    for v in ["IdeaIC2025.3", "IdeaIC2026.1"] {
      try home.file("\(base)/\(v)/a.xml", bytes: 10)
      try age(home, "\(base)/\(v)", days: 90)
    }
    let found = await JetBrainsVersionsDetector().detect(
      in: ctx(home, apps: [app("IntelliJ IDEA CE")]))
    withExtendedLifetime(home) { #expect(found.map(\.id) == ["jetbrains:IdeaIC2025.3"]) }
  }

  @Test func jetbrainsRecentNewestOfUninstalledKept() async throws {
    let home = try TempHome()
    let base = "Library/Application Support/JetBrains"
    for v in ["GoLand2025.1", "GoLand2025.2"] { try home.file("\(base)/\(v)/a.xml", bytes: 10) }
    try age(home, "\(base)/GoLand2025.1", days: 90)
    try age(home, "\(base)/GoLand2025.2", days: 5)
    let found = await JetBrainsVersionsDetector().detect(in: ctx(home))
    withExtendedLifetime(home) { #expect(found.map(\.id) == ["jetbrains:GoLand2025.1"]) }
  }

  @Test func jetbrainsFlagsAllOfUninstalled() async throws {
    let home = try TempHome()
    let base = "Library/Application Support/JetBrains"
    for v in ["GoLand2025.1", "GoLand2025.2"] {
      try home.file("\(base)/\(v)/a.xml", bytes: 10)
      try age(home, "\(base)/\(v)", days: 90)
    }
    let found = await JetBrainsVersionsDetector().detect(in: ctx(home, apps: [app("Rider")]))
    withExtendedLifetime(home) {
      #expect(found.map(\.id) == ["jetbrains:GoLand2025.1", "jetbrains:GoLand2025.2"])
    }
  }

  @Test func jetbrainsIgnoresNonVersionFolders() async throws {
    let home = try TempHome()
    let base = "Library/Application Support/JetBrains"
    for v in ["consent-options", "acp-agents", "Rider", "Rider2025"] {
      try home.file("\(base)/\(v)/a.xml", bytes: 10)
    }
    let found = await JetBrainsVersionsDetector().detect(in: ctx(home))
    withExtendedLifetime(home) { #expect(found.isEmpty) }
  }
}
