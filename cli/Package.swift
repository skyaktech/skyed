// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "cli",
  platforms: [.macOS("27.0")],
  products: [
    .library(name: "FileRequest", targets: ["FileRequest"]),
    // Becomes `skyed` in the app. Here, macOS couldn't tell that name from the app's own, `Skyed`.
    .executable(name: "skyed-cli", targets: ["skyed-cli"]),
  ],
  targets: [
    // What the command asks the app to open. Both use it.
    .target(name: "FileRequest"),
    .executableTarget(name: "skyed-cli", dependencies: ["FileRequest"]),
    .testTarget(name: "FileRequestTests", dependencies: ["FileRequest"]),
  ]
)
