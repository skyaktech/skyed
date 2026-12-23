// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "bench",
  platforms: [.macOS("27.0")],
  targets: [
    .target(name: "BenchCore"),
    .executableTarget(name: "bench", dependencies: ["BenchCore"]),
    // A small app with a known delay, memory use and CPU load, launched by the tests.
    .executableTarget(name: "BenchFixture"),
    .testTarget(name: "BenchCoreTests", dependencies: ["BenchCore", "BenchFixture", "bench"]),
  ]
)
