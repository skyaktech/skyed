import Driver
import Foundation
import Synchronization
import Testing

/// A copy of Skyed with its own bundle ID, so the tests don't touch the settings of the real one.
struct Skyed {
  let folder: URL
  /// The `skyed` command.
  let command: URL
  private let app: URL
  private var steps: URL { folder.appending(path: "steps.json") }
  private var seen: URL { folder.appending(path: "seen.json") }

  /// macOS takes copies with the same ID for the same app. It can give a file to the wrong one, and
  /// they share their settings. So copies that run at the same time have different numbers. They are
  /// used again, because every ID leaves a settings file behind.
  private static let numbersInUse = Mutex<Set<Int>>([])
  private let number: Int

  init() throws {
    number = Self.numbersInUse.withLock { used in
      let free = (1...).first { !used.contains($0) }!
      used.insert(free)
      return free
    }
    let files = FileManager.default
    folder = files.temporaryDirectory.resolvingSymlinksInPath()
      .appending(path: "skyed-\(UUID().uuidString)")
    app = folder.appending(path: "Skyed.app")
    let contents = app.appending(path: "Contents")
    command = contents.appending(path: "Helpers/skyed")
    for name in ["MacOS", "Helpers"] {
      try files.createDirectory(
        at: contents.appending(path: name), withIntermediateDirectories: true)
    }
    try files.copyItem(
      at: Self.products.appending(path: "Skyed"), to: contents.appending(path: "MacOS/Skyed"))
    try files.copyItem(at: Self.products.appending(path: "skyed-cli"), to: command)
    let driver = contents.appending(path: "Helpers/libDriver.dylib")
    try files.copyItem(at: Self.products.appending(path: "libDriver.dylib"), to: driver)

    let info = URL(filePath: #filePath).appending(path: "../../../Info.plist").standardized
    var plist =
      try PropertyListSerialization.propertyList(from: Data(contentsOf: info), format: nil)
      as! [String: Any]
    plist["CFBundleIdentifier"] = "tech.skyak.skyed.tests.\(number)"
    let environment = [
      "DYLD_INSERT_LIBRARIES": driver.path,
      "SKYED_DRIVER_STEPS": steps.path, "SKYED_DRIVER_SEEN": seen.path,
    ]
    let own = plist["LSEnvironment"] as? [String: String] ?? [:]
    plist["LSEnvironment"] = own.merging(environment) { $1 }
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
      .write(to: contents.appending(path: "Info.plist"))
  }

  private static let products = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
  private final class Marker {}

  /// In milliseconds. Someone would notice a key or a scroll that takes longer. CI's Macs are slower and
  /// often busy, so there it only catches a window that gets stuck.
  static let noticeable: Double = ProcessInfo.processInfo.environment["CI"] == nil ? 50 : 200

  private static let registry = URL(
    filePath: "/System/Library/Frameworks/CoreServices.framework/Frameworks/"
      + "LaunchServices.framework/Support/lsregister")

  /// Whether macOS has this copy in its list of apps, where it stays after its files are gone.
  func isRegistered() throws -> Bool {
    let list = try Self.run(Self.registry, ["-dump", "Bundle"], in: URL(filePath: "/"))
    try #require(list.status == 0)
    // Much faster than looking for a `String`, because the list can have 100 MB.
    return Data(list.output.utf8).range(of: Data(folder.lastPathComponent.utf8)) != nil
  }

  func delete() {
    // Otherwise macOS remembers every copy, and goes through them when the real Skyed starts.
    _ = try? Self.run(Self.registry, ["-u", app.path], in: folder)
    try? FileManager.default.removeItem(at: folder)
    _ = Self.numbersInUse.withLock { $0.remove(number) }
  }

  func file(_ name: String, _ data: Data) throws -> URL {
    let file = folder.appending(path: name)
    try data.write(to: file)
    return file
  }

  /// Opens the files with `open`, runs the steps and returns what each of them saw.
  /// Returns when Skyed has quit, which it has to do within this many seconds.
  func open(_ files: [URL], _ steps: [Step], within limit: TimeInterval = 60) throws -> [Seen] {
    try run(steps, within: limit) {
      let result = try Self.run(
        URL(filePath: "/usr/bin/open"),
        ["-g", "-n", "-a", app.path] + files.map(\.path),
        in: folder)
      #expect(result == Finished())
    }
  }

  /// Runs the steps in the app that `launch` launches.
  func run(
    _ steps: [Step], within limit: TimeInterval = 60, _ launch: () throws -> Void
  ) throws -> [Seen] {
    try? FileManager.default.removeItem(at: seen)
    try JSONEncoder().encode(steps).write(to: self.steps)
    try launch()

    let end = Date(timeIntervalSinceNow: limit)
    while let process = try processes().first {
      while kill(process, 0) == 0, Date() < end { Thread.sleep(forTimeInterval: 0.05) }
      guard Date() < end else {
        for process in try processes() { kill(process, SIGKILL) }
        Issue.record("Skyed didn't quit")
        break
      }
    }
    let output = try JSONDecoder().decode(Output.self, from: Data(contentsOf: seen))
    if let error = output.error { Issue.record("\(error)") }
    if case .quit = steps.last { #expect(output.hasQuit, "Skyed has to quit, and not crash") }
    let looks = steps.count {
      switch $0 {
      case .see, .seeFile, .seeSuggestion, .seeFind, .watch, .watchSearch, .watchScroll,
        .watchKeys, .watchSave, .settle, .seeTexts, .seeElements, .hearLine:
        true
      default: false
      }
    }
    try #require(output.seen.count == looks)
    return output.seen
  }

  /// Waits until this many steps have seen something.
  func wait(until count: Int) throws {
    let end = Date(timeIntervalSinceNow: 20)
    while Date() < end {
      if let data = try? Data(contentsOf: seen),
        try JSONDecoder().decode(Output.self, from: data).seen.count >= count
      {
        return
      }
      Thread.sleep(forTimeInterval: 0.02)
    }
    Issue.record("Waited 20 s for \(count) steps")
  }

  /// Every running copy of this app. Each has its own Dock icon.
  func processes() throws -> [pid_t] {
    let result = try Self.run(
      URL(filePath: "/usr/bin/pgrep"), ["-f", app.path + "/Contents/MacOS/Skyed"], in: folder)
    return result.output.split(separator: "\n").map { pid_t($0)! }
  }

  /// Runs `skyed` in the folder of this copy.
  func command(_ arguments: String..., through link: URL? = nil) throws -> Finished {
    try Self.run(link ?? command, arguments, in: folder)
  }

  struct Finished: Equatable {
    var status: Int32 = 0
    var output = ""
    var errors = ""
  }

  private static func run(
    _ program: URL, _ arguments: [String], in folder: URL
  ) throws -> Finished {
    let process = Process()
    let (output, errors) = (Pipe(), Pipe())
    process.executableURL = program
    process.arguments = arguments
    process.currentDirectoryURL = folder
    // Skyed gets the environment too. The one of `swift test` makes it load the driver from the build
    // folder. If that is on an external disk, macOS asks whether Skyed may use it, and Skyed hangs
    // until someone answers.
    process.environment = [:]
    process.standardOutput = output
    process.standardError = errors
    try process.run()
    let texts = try [output, errors].map {
      String(decoding: try $0.fileHandleForReading.readToEnd() ?? Data(), as: UTF8.self)
    }
    process.waitUntilExit()
    return Finished(status: process.terminationStatus, output: texts[0], errors: texts[1])
  }
}
