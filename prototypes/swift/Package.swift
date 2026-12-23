// swift-tools-version: 6.2
import PackageDescription

// Package.resolved pins every dependency to a commit. Neon's last release is from January 2024 and needs
// an older SwiftTreeSitter, so Neon is pinned to a commit here, and that commit asks for
// SwiftTreeSitter's `main` branch.
let package = Package(
  name: "SkyedSwift",
  platforms: [.macOS("27.0")],
  dependencies: [
    .package(
      url: "https://github.com/ChimeHQ/Neon", revision: "484d6fb9e0c4fb679a1d5f5ddaf2cac2ecf21165"),
    .package(url: "https://github.com/ChimeHQ/SwiftTreeSitter", branch: "main"),
    .package(url: "https://github.com/tree-sitter/tree-sitter-json", exact: "0.24.8"),
    .package(url: "https://github.com/tree-sitter/tree-sitter-rust", exact: "0.24.2"),
  ],
  targets: [
    .executableTarget(
      name: "SkyedSwift",
      dependencies: [
        "Neon",
        "SwiftTreeSitter",
        .product(name: "TreeSitterJSON", package: "tree-sitter-json"),
        .product(name: "TreeSitterRust", package: "tree-sitter-rust"),
      ])
  ]
)
