// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Clearly",
  defaultLocalization: "en",
  platforms: [.macOS(.v14)],
  products: [
    .library(name: "ClearlySystem", targets: ["ClearlySystem"]),
    .library(name: "ClearlyCore", targets: ["ClearlyCore"]),
    .library(name: "ClearlyCleaning", targets: ["ClearlyCleaning"]),
  ],
  targets: [
    .target(name: "ClearlySystem"),
    .target(
      name: "ClearlyCore",
      dependencies: ["ClearlySystem"],
      resources: [
        .process("Resources/Rules.xcstrings"), .process("Resources/known-apps.json"),
        .process("Resources/projects.json"),
        .copy("Resources/Rules"),
      ]
    ),
    .target(name: "ClearlyCleaning", dependencies: ["ClearlyCore", "ClearlySystem"]),
    .target(name: "ClearlyTestSupport", dependencies: ["ClearlySystem", "ClearlyCore"]),
    .executableTarget(name: "clearly", dependencies: ["ClearlyCore", "ClearlySystem"]),
    .testTarget(
      name: "ClearlySystemTests", dependencies: ["ClearlySystem", "ClearlyTestSupport"]),
    .testTarget(name: "ClearlyCoreTests", dependencies: ["ClearlyCore", "ClearlyTestSupport"]),
    .testTarget(
      name: "ClearlyCleaningTests", dependencies: ["ClearlyCleaning", "ClearlyTestSupport"]),
  ]
)
