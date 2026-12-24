import AppKit

public struct BenchError: Error, CustomStringConvertible {
  public var description: String
  init(_ description: String) { self.description = description }
}

public struct Options {
  public var app: URL
  public var file: URL?
  /// The app reports its first text, so wait for that before `settle` starts.
  public var firstText = false
  /// Opened while the app is running, after everything else is measured. Needs `firstText`.
  public var then: URL?
  /// A library to load into the app that reports the first text and the key presses for it.
  public var driver: URL?
  /// The app types into the file and reports every key press, before `settle` starts. Needs
  /// `firstText`.
  public var keys = false
  public var runs = 20
  /// Seconds between the window and the memory reading.
  public var settle = 5.0
  /// Seconds over which idle CPU is averaged, after `settle`.
  public var idle = 5.0
  public var windowTimeout = 30.0
  public var quitTimeout = 10.0
  /// Seconds between launches. Without a pause, macOS sometimes sends the file to the app that has
  /// just quit, and the launch fails with error -600.
  public var pause = 1.0
}

extension Options {
  public init(app: URL) { self.init(app: app, file: nil) }
}

private struct Sample {
  var windowMs: Double
  var firstTextMs: Double?
  var memoryMB: Double
  var idleCPUPercent: Double
  var anotherFileMs: Double?
  var keyPressesMs: [Double]?
}

/// How many key presses an app reports with `keys`.
let keyPresses = 100

/// Launches the app once to warm the disk cache, then `runs` times to measure it.
public func measureApp(_ options: Options, progress: (String) -> Void = { _ in }) throws -> Report {
  guard options.runs > 0 else { throw BenchError("runs must be at least 1") }
  guard let bundle = Bundle(url: options.app), bundle.executableURL != nil,
    options.app.pathExtension == "app"
  else { throw BenchError("\(options.app.path) is not an app") }
  for file in [options.file, options.then, options.driver].compactMap({ $0 })
  where !FileManager.default.fileExists(atPath: file.path) {
    throw BenchError("\(file.path) doesn't exist")
  }
  guard options.firstText || (options.then == nil && !options.keys) else {
    throw BenchError("another file and key presses need the first text")
  }

  progress("warm-up launch, not counted")
  _ = try launch(options, progress)
  var samples: [Sample] = []
  for run in 1...options.runs {
    progress("launch \(run) of \(options.runs)")
    samples.append(try launch(options, progress))
  }
  let texts = samples.compactMap(\.firstTextMs)
  let others = samples.compactMap(\.anotherFileMs)
  let keys = samples.compactMap(\.keyPressesMs)
  return Report(
    app: options.app.deletingPathExtension().lastPathComponent,
    version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?",
    file: options.file?.lastPathComponent,
    windowMs: samples.map(\.windowMs), firstTextMs: options.firstText ? texts : nil,
    memoryMB: samples.map(\.memoryMB), idleCPUPercent: samples.map(\.idleCPUPercent),
    anotherFileMs: options.then == nil ? nil : others,
    keyPressMs: options.keys ? keys.map(median) : nil,
    slowKeyPressMs: options.keys ? keys.map { $0.sorted()[keyPresses * 95 / 100 - 1] } : nil)
}

private func launch(_ options: Options, _ progress: (String) -> Void) throws -> Sample {
  guard Processes.running(in: options.app).isEmpty else {
    throw BenchError("\(options.app.lastPathComponent) is already running, quit it first")
  }
  let textFile = FileManager.default.temporaryDirectory.appending(
    path: "bench-\(UUID().uuidString)")
  let keysFile = textFile.appendingPathExtension("keys")
  defer { for file in [textFile, keysFile] { try? FileManager.default.removeItem(at: file) } }
  let configuration = NSWorkspace.OpenConfiguration()
  if options.firstText { configuration.environment = ["SKYED_BENCH_FIRST_TEXT": textFile.path] }
  if options.keys { configuration.environment["SKYED_BENCH_KEYS"] = keysFile.path }
  if let driver = options.driver {
    configuration.environment["DYLD_INSERT_LIBRARIES"] = driver.path
  }
  configuration.addsToRecentItems = false

  let launched = Launched(app: options.app)
  defer {
    quit(launched, options, progress)
    Thread.sleep(forTimeInterval: options.pause)
  }
  let start = now()
  if let file = options.file {
    NSWorkspace.shared.open([file], withApplicationAt: options.app, configuration: configuration) {
      launched.finish($0?.processIdentifier, $1)
    }
  } else {
    NSWorkspace.shared.openApplication(at: options.app, configuration: configuration) {
      launched.finish($0?.processIdentifier, $1)
    }
  }

  func wait<Value>(for name: String, since start: UInt64, _ value: () throws -> Value?) throws
    -> Value
  {
    while true {
      if let value = try value() { return value }
      if let error = launched.error { throw BenchError("launch failed: \(error as NSError)") }
      guard milliseconds(since: start) < options.windowTimeout * 1000 else {
        throw BenchError("no \(name) after \(options.windowTimeout) seconds")
      }
      usleep(1000)
    }
  }
  let windowMs = try wait(for: "window", since: start) {
    hasWindow(launched) ? milliseconds(since: start) : nil
  }
  let firstTextMs =
    options.firstText
    ? try wait(for: "first text", since: start) { try firstText(in: textFile, start: start) } : nil
  let keysMs =
    options.keys ? try wait(for: "key presses", since: now()) { try keyTimes(in: keysFile) } : nil

  Thread.sleep(forTimeInterval: options.settle)
  let before = try Processes.usage(of: Processes.group(of: launched.processes))
  let idleStart = now()
  Thread.sleep(forTimeInterval: options.idle)
  let after = try Processes.usage(of: Processes.group(of: launched.processes))
  let idleNanoseconds = Double(now() - idleStart)
  guard !launched.processes.isEmpty else { throw BenchError("the app quit while being measured") }

  // Per process, so that a helper that exits meanwhile doesn't cancel out what the others used.
  let cpuNanoseconds = after.reduce(0) { sum, process in
    sum + process.value.cpuNanoseconds - (before[process.key]?.cpuNanoseconds ?? 0)
  }

  var anotherFileMs: Double?
  if let another = options.then {
    // The app writes the file again when the text of the next file shows.
    try FileManager.default.removeItem(at: textFile)
    let start = now()
    NSWorkspace.shared.open([another], withApplicationAt: options.app, configuration: configuration)
    { if let error = $1 { launched.finish($0?.processIdentifier, error) } }
    anotherFileMs = try wait(for: "text of the other file", since: start) {
      try firstText(in: textFile, start: start)
    }
  }
  return Sample(
    windowMs: windowMs, firstTextMs: firstTextMs,
    memoryMB: Double(before.values.reduce(0) { $0 + $1.memoryBytes }) / 1_048_576,
    idleCPUPercent: cpuNanoseconds / idleNanoseconds * 100,
    anotherFileMs: anotherFileMs, keyPressesMs: keysMs)
}

/// True if the app has a normal window on screen. Menu bar items and tiny helper windows don't
/// count. Needs no Screen Recording permission.
private func hasWindow(_ launched: Launched) -> Bool {
  let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
  let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[CFString: Any]] ?? []
  return windows.contains { window in
    guard window[kCGWindowLayer] as? Int == 0, window[kCGWindowAlpha] as? Double ?? 0 > 0,
      let pid = window[kCGWindowOwnerPID] as? pid_t,
      let bounds = (window[kCGWindowBounds] as? NSDictionary)
        .flatMap({ CGRect(dictionaryRepresentation: $0) })
    else { return false }
    return bounds.width >= 100 && bounds.height >= 100 && launched.owns(pid)
  }
}

private func firstText(in file: URL, start: UInt64) throws -> Double? {
  guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
  guard let time = UInt64(text.trimmingCharacters(in: .whitespacesAndNewlines)), time >= start
  else {
    throw BenchError("bad first text time: \(text)")
  }
  return Double(time - start) / 1_000_000
}

/// One line per key press: when it was sent and when it showed.
private func keyTimes(in file: URL) throws -> [Double]? {
  guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
  let times = text.split(separator: "\n").compactMap { line -> Double? in
    let pair = line.split(separator: " ").compactMap { UInt64($0) }
    guard pair.count == 2, pair[1] >= pair[0] else { return nil }
    return Double(pair[1] - pair[0]) / 1_000_000
  }
  guard times.count == keyPresses else {
    throw BenchError("\(times.count) good key presses instead of \(keyPresses)")
  }
  return times
}

/// Asks the app to quit, and stops whatever is left of it after `quitTimeout`.
private func quit(_ launched: Launched, _ options: Options, _ progress: (String) -> Void) {
  // After a timeout the app may still be on its way.
  let asked = now()
  while !launched.isFinished, milliseconds(since: asked) < options.quitTimeout * 1000 {
    usleep(20_000)
  }
  let apps = launched.processes
  let group = Processes.group(of: apps)
  for pid in apps { NSRunningApplication(processIdentifier: pid)?.terminate() }
  let start = now()
  while milliseconds(since: start) < options.quitTimeout * 1000 {
    if !group.contains(where: Processes.isRunning) { return }
    usleep(20_000)
  }
  let left = group.filter(Processes.isRunning)
  progress(
    "still running after \(options.quitTimeout) seconds, stopping: "
      + left.compactMap(Processes.path).joined(separator: ", "))
  for pid in left where kill(pid, SIGKILL) != 0 && errno != ESRCH {
    progress("couldn't stop process \(pid): \(String(cString: strerror(errno)))")
  }
}

/// The clock that apps use to report their first text.
private func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

private func milliseconds(since start: UInt64) -> Double { Double(now() - start) / 1_000_000 }

/// What one launch started. macOS reports the result on another thread.
private final class Launched: @unchecked Sendable {
  private let app: URL
  private let lock = NSLock()
  private var result: (pid: pid_t?, error: Error?)?

  init(app: URL) { self.app = app }

  func finish(_ pid: pid_t?, _ error: Error?) { lock.withLock { result = (pid, error) } }

  var isFinished: Bool { lock.withLock { result != nil } }
  var error: Error? { lock.withLock { result?.error } }

  var processes: Set<pid_t> {
    let reported = lock.withLock { result?.pid }.flatMap { Processes.isRunning($0) ? $0 : nil }
    return Set(Processes.running(in: app) + (reported.map { [$0] } ?? []))
  }

  /// Checks the path, because a window can appear before macOS reports the launch, and the
  /// reported process, because macOS can run a downloaded app from another path.
  func owns(_ pid: pid_t) -> Bool {
    lock.withLock { result?.pid } == pid || Processes.isRunning(pid, in: app)
  }
}
