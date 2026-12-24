// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "core",
  platforms: [.macOS("27.0")],
  products: [.library(name: "SkyedCore", targets: ["SkyedCore"])],
  targets: [
    .target(name: "SkyedCore"),
    // Saves over and over until the tests kill it.
    .executableTarget(name: "SaveFixture", dependencies: ["SkyedCore"]),
    .testTarget(name: "SkyedCoreTests", dependencies: ["SkyedCore", "SaveFixture"]),
  ]
)
