// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "core",
  platforms: [.macOS("27.0")],
  products: [.library(name: "SkyedCore", targets: ["SkyedCore"])],
  // See decisions 002, 009 and 010 in docs/decisions/. Package.resolved pins commits.
  dependencies: [
    .package(url: "https://github.com/tree-sitter/swift-tree-sitter", exact: "0.10.0"),
    .package(url: "https://github.com/tree-sitter/tree-sitter-bash", exact: "0.25.1"),
    .package(url: "https://github.com/tree-sitter/tree-sitter-css", exact: "0.23.2"),
    .package(url: "https://github.com/tree-sitter/tree-sitter-html", exact: "0.23.2"),
    .package(url: "https://github.com/tree-sitter/tree-sitter-javascript", exact: "0.23.1"),
    .package(url: "https://github.com/tree-sitter/tree-sitter-json", exact: "0.24.8"),
    .package(url: "https://github.com/tree-sitter-grammars/tree-sitter-markdown", exact: "0.5.4"),
    .package(url: "https://github.com/tree-sitter/tree-sitter-python", exact: "0.23.6"),
    .package(url: "https://github.com/tree-sitter/tree-sitter-rust", exact: "0.24.2"),
    .package(
      url: "https://github.com/alex-pinkus/tree-sitter-swift", exact: "0.7.6-with-generated-files"),
    .package(url: "https://github.com/tree-sitter-grammars/tree-sitter-toml", exact: "0.7.0"),
    .package(url: "https://github.com/tree-sitter/tree-sitter-typescript", exact: "0.23.2"),
    .package(url: "https://github.com/tree-sitter-grammars/tree-sitter-yaml", exact: "0.8.0"),
  ],
  targets: [
    .target(
      name: "SkyedCore",
      dependencies: [
        .product(name: "SwiftTreeSitter", package: "swift-tree-sitter"),
        .product(name: "TreeSitterBash", package: "tree-sitter-bash"),
        .product(name: "TreeSitterCSS", package: "tree-sitter-css"),
        .product(name: "TreeSitterHTML", package: "tree-sitter-html"),
        .product(name: "TreeSitterJavaScript", package: "tree-sitter-javascript"),
        .product(name: "TreeSitterJSON", package: "tree-sitter-json"),
        .product(name: "TreeSitterMarkdown", package: "tree-sitter-markdown"),
        .product(name: "TreeSitterPython", package: "tree-sitter-python"),
        .product(name: "TreeSitterRust", package: "tree-sitter-rust"),
        .product(name: "TreeSitterSwift", package: "tree-sitter-swift"),
        .product(name: "TreeSitterTOML", package: "tree-sitter-toml"),
        .product(name: "TreeSitterTypeScript", package: "tree-sitter-typescript"),
        .product(name: "TreeSitterYAML", package: "tree-sitter-yaml"),
      ],
      resources: [.embedInCode("Highlighting/Queries")]),
    // Saves over and over until the tests kill it.
    .executableTarget(name: "SaveFixture", dependencies: ["SkyedCore"]),
    // Tries random files, see `make fuzz`. `Coverage` tells it which code an input reached.
    .target(name: "Coverage"),
    .executableTarget(name: "Fuzz", dependencies: ["Coverage", "SkyedCore"]),
    .testTarget(
      name: "SkyedCoreTests", dependencies: ["SkyedCore", "SaveFixture"], exclude: ["Examples"]),
  ]
)
