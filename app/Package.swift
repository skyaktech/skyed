// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "app",
  platforms: [.macOS("27.0")],
  products: [.library(name: "Driver", type: .dynamic, targets: ["Driver", "DriverLoader"])],
  dependencies: [.package(path: "../cli"), .package(path: "../core")],
  targets: [
    .executableTarget(
      name: "Skyed",
      dependencies: [
        "CutText", .product(name: "FileRequest", package: "cli"),
        .product(name: "SkyedCore", package: "core"),
      ]),
    .target(name: "CutText"),
    // The tests load this into Skyed to press keys and read the window. It isn't part of the app.
    .target(name: "Driver"),
    .target(
      name: "DriverLoader", dependencies: ["Driver"], linkerSettings: [.linkedFramework("AppKit")]),
    .testTarget(
      name: "FlowTests",
      dependencies: [
        "Skyed", "Driver", "DriverLoader", .product(name: "skyed-cli", package: "cli"),
      ]),
  ]
)
