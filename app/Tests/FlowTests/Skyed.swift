import Driver
import Foundation
import Testing

/// A copy of Skyed with its own bundle ID, so the tests don't touch the settings of the real one.
struct Skyed {
  let folder: URL
  private let app: URL
  private var driver: URL { folder.appending(path: "libDriver.dylib") }

  init() throws {
    let files = FileManager.default
    folder = files.temporaryDirectory.resolvingSymlinksInPath()
      .appending(path: "skyed-\(UUID().uuidString)")
    app = folder.appending(path: "Skyed.app")
    let contents = app.appending(path: "Contents")
    try files.createDirectory(
      at: contents.appending(path: "MacOS"), withIntermediateDirectories: true)
    try files.copyItem(
      at: Self.products.appending(path: "Skyed"), to: contents.appending(path: "MacOS/Skyed"))
    // If this repository is on an external disk, macOS doesn't let Skyed load it from there.
    try files.copyItem(at: Self.products.appending(path: "libDriver.dylib"), to: driver)
    let info = URL(filePath: #filePath).appending(path: "../../../Info.plist").standardized
    var plist =
      try PropertyListSerialization.propertyList(from: Data(contentsOf: info), format: nil)
      as! [String: Any]
    plist["CFBundleIdentifier"] = Self.bundleID
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
      .write(to: contents.appending(path: "Info.plist"))
  }

  static let bundleID = "tech.skyak.skyed.tests"
  private static let products = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
  private final class Marker {}

  func delete() { try? FileManager.default.removeItem(at: folder) }

  func file(_ name: String, _ data: Data) throws -> URL {
    let file = folder.appending(path: name)
    try data.write(to: file)
    return file
  }

  /// Opens the files from the terminal, runs the steps and returns what each `see` saw.
  /// Returns when Skyed has quit.
  func open(_ files: [URL], _ steps: [Step]) throws -> [Seen] {
    let run = folder.appending(path: UUID().uuidString)
    let seen = run.appendingPathExtension("seen")
    try JSONEncoder().encode(steps).write(to: run)

    let open = Process()
    open.executableURL = URL(filePath: "/usr/bin/open")
    let environment = [
      "DYLD_INSERT_LIBRARIES": driver.path,
      "SKYED_DRIVER_STEPS": run.path, "SKYED_DRIVER_SEEN": seen.path,
    ]
    open.arguments =
      ["-g", "-W", "-n", "-a", app.path] + environment.flatMap { ["--env", "\($0)=\($1)"] }
      + files.map(\.path)
    try open.run()

    let end = Date(timeIntervalSinceNow: 60)
    while open.isRunning, Date() < end { Thread.sleep(forTimeInterval: 0.05) }
    if open.isRunning {
      // Both Skyed and `open` have the folder in their command.
      try Process.run(URL(filePath: "/usr/bin/pkill"), arguments: ["-KILL", "-f", folder.path])
        .waitUntilExit()
      Issue.record("Skyed didn't quit")
    }
    let output = try JSONDecoder().decode(Output.self, from: Data(contentsOf: seen))
    if let error = output.error { Issue.record("\(error)") }
    try #require(output.seen.count == steps.count { if case .see = $0 { true } else { false } })
    return output.seen
  }
}
