// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "core",
  platforms: [.macOS("27.0")],
  products: [.library(name: "SkyedCore", targets: ["SkyedCore"])],
  targets: [
    .target(name: "SkyedCore"),
    .testTarget(name: "SkyedCoreTests", dependencies: ["SkyedCore"]),
  ]
)
