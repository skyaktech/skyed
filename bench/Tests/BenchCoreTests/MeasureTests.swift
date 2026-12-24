import XCTest

@testable import BenchCore

/// These launch a real app, so they need a logged-in Mac.
final class MeasureTests: XCTestCase {
  private var folder: URL!

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory.appending(path: "bench-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try FileManager.default.removeItem(at: folder)
  }

  private func fixture(_ settings: [String: Double]) throws -> URL {
    let app = folder.appending(path: "Fixture.app")
    let macOS = app.appending(path: "Contents/MacOS")
    try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
    let built = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
      .appending(path: "BenchFixture")
    try FileManager.default.copyItem(at: built, to: macOS.appending(path: "BenchFixture"))
    var plist: [String: Any] = settings
    plist["CFBundleExecutable"] = "BenchFixture"
    plist["CFBundleIdentifier"] = "tech.skyak.bench.\(UUID().uuidString)"
    plist["CFBundlePackageType"] = "APPL"
    plist["CFBundleShortVersionString"] = "1.2"
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
      .write(to: app.appending(path: "Contents/Info.plist"))
    return app
  }

  private func options(_ app: URL, runs: Int = 1, windowTimeout: Double = 20) -> Options {
    Options(app: app, runs: runs, settle: 1, idle: 1, windowTimeout: windowTimeout, quitTimeout: 3)
  }

  func testLaunchesTwentyTimesByDefault() {
    XCTAssertEqual(Options(app: folder).runs, 20)
  }

  func testMeasuresEveryRunAndLeavesNothingRunning() throws {
    let app = try fixture([:])
    let report = try measureApp(options(app, runs: 3))
    XCTAssertEqual(report.app, "Fixture")
    XCTAssertEqual(report.version, "1.2")
    XCTAssertEqual(report.windowMs.count, 3)
    XCTAssertEqual(report.memoryMB.count, 3)
    XCTAssertEqual(report.idleCPUPercent.count, 3)
    XCTAssertNil(report.firstTextMs)
    XCTAssertLessThan(median(report.idleCPUPercent), 20)
    XCTAssertTrue(Processes.running(in: app).isEmpty)
  }

  func testWindowTimeIncludesTheDelayBeforeTheWindow() throws {
    let report = try measureApp(options(try fixture(["WindowDelay": 1.5])))
    XCTAssertGreaterThan(report.windowMs[0], 1500)
    XCTAssertLessThan(report.windowMs[0], 6000)
  }

  func testReportsFirstTextFromOurOwnBuilds() throws {
    var options = options(try fixture(["TextDelay": 2.5]))
    options.firstText = true
    let report = try measureApp(options)
    let text = try XCTUnwrap(report.firstTextMs?.first)
    XCTAssertGreaterThan(text, 2500)
    XCTAssertLessThan(text, 6000)
  }

  func testMemoryIncludesHelperProcesses() throws {
    let report = try measureApp(options(try fixture(["HelperMB": 300])))
    XCTAssertGreaterThan(report.memoryMB[0], 300)
    XCTAssertLessThan(report.memoryMB[0], 500)
  }

  func testCPUShowsABusyApp() throws {
    let report = try measureApp(options(try fixture(["Busy": 1])))
    XCTAssertGreaterThan(report.idleCPUPercent[0], 50)
    XCTAssertLessThan(report.idleCPUPercent[0], 150)
  }

  func testHelperThatExitsDoesNotHideTheCPUOfTheApp() throws {
    let report = try measureApp(options(try fixture(["Busy": 1, "HelperBurns": 1])))
    XCTAssertGreaterThan(report.idleCPUPercent[0], 50)
  }

  func testOpensTheFile() throws {
    let file = folder.appending(path: "sample.txt")
    try Data("text".utf8).write(to: file)
    var options = options(try fixture(["NeedsFile": 1, "WindowDelay": 0.5]), windowTimeout: 5)
    options.file = file
    XCTAssertEqual(try measureApp(options).file, "sample.txt")
  }

  func testFailsWhenTheFirstTextNeverComes() throws {
    var options = options(try fixture([:]), windowTimeout: 2)
    options.firstText = true
    XCTAssertThrowsError(try measureApp(options))
  }

  func testReportsAnotherFileOpenedWhileTheAppRuns() throws {
    let file = folder.appending(path: "another.txt")
    try Data("text".utf8).write(to: file)
    // The second delay is shorter, so reading the first report again would fail.
    var options = options(try fixture(["TextDelay": 1.5, "AnotherDelay": 0.7]))
    options.firstText = true
    options.then = file
    let report = try measureApp(options)
    let another = try XCTUnwrap(report.anotherFileMs?.first)
    XCTAssertGreaterThan(another, 700)
    XCTAssertLessThan(another, 1500)
  }

  func testFailsWhenTheOtherFileNeverShows() throws {
    let file = folder.appending(path: "another.txt")
    try Data("text".utf8).write(to: file)
    var options = options(try fixture(["TextDelay": 0.1]), windowTimeout: 4)
    options.firstText = true
    options.then = file
    XCTAssertThrowsError(try measureApp(options))
  }

  func testReportsKeyPresses() throws {
    // The fixture reports 100 key presses: 1 ms, 2 ms, and so on up to 100 ms.
    var options = options(try fixture(["TextDelay": 0.1, "Keys": 100]))
    options.firstText = true
    options.keys = true
    let report = try measureApp(options)
    XCTAssertEqual(try XCTUnwrap(report.keyPressMs?.first), 50.5, accuracy: 0.01)
    XCTAssertEqual(try XCTUnwrap(report.slowKeyPressMs?.first), 95, accuracy: 0.01)
  }

  func testRefusesTooFewKeyPresses() throws {
    var options = options(try fixture(["TextDelay": 0.1, "Keys": 99]))
    options.firstText = true
    options.keys = true
    XCTAssertThrowsError(try measureApp(options))
  }

  func testRefusesKeysOrAnotherFileWithoutTheFirstText() throws {
    let app = try fixture([:])
    var keys = options(app)
    keys.keys = true
    XCTAssertThrowsError(try measureApp(keys))
    var another = options(app)
    another.then = app
    XCTAssertThrowsError(try measureApp(another))
  }

  func testRefusesAnotherFileThatDoesNotExist() throws {
    var options = options(try fixture(["TextDelay": 0.1, "AnotherDelay": 0.1]))
    options.firstText = true
    options.then = folder.appending(path: "missing.txt")
    XCTAssertThrowsError(try measureApp(options))
  }

  func testCommandLineMeasuresKeysAndAnotherFile() throws {
    let app = try fixture(["TextDelay": 0.1, "AnotherDelay": 0.1, "Keys": 100])
    let file = folder.appending(path: "another.txt")
    try Data("text".utf8).write(to: file)
    let json = folder.appending(path: "a.json")
    let status = try bench([
      "run", app.path, "--first-text", "--keys", "--then", file.path, "--json", json.path,
      "--runs", "1", "--settle", "0.5", "--idle", "0.5",
    ])
    XCTAssertEqual(status, 0)
    let report = try JSONDecoder().decode(Report.self, from: Data(contentsOf: json))
    XCTAssertEqual(report.keyPressMs?.count, 1)
    XCTAssertEqual(report.anotherFileMs?.count, 1)
  }

  func testCommandLineRunsAndCompares() throws {
    let app = try fixture([:])
    let json = folder.appending(path: "a.json")
    let short = ["--runs", "1", "--settle", "0.5", "--idle", "0.5"]
    XCTAssertEqual(try bench(["run", app.path, "--json", json.path] + short), 0)
    XCTAssertEqual(try bench(["compare", json.path, json.path]), 0)

    var slower = try JSONDecoder().decode(Report.self, from: Data(contentsOf: json))
    slower.windowMs[0] *= 2
    let other = folder.appending(path: "b.json")
    try JSONEncoder().encode(slower).write(to: other)
    XCTAssertEqual(try bench(["compare", json.path, other.path]), 1)
    XCTAssertEqual(try bench(["run", app.path, "--runs", "none"]), 2)
  }

  private func bench(_ arguments: [String]) throws -> Int32 {
    let built = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
    let process = try Process.run(built.appending(path: "bench"), arguments: arguments)
    process.waitUntilExit()
    return process.terminationStatus
  }

  func testStopsAnAppThatRefusesToQuit() throws {
    let app = try fixture(["IgnoresQuit": 1])
    _ = try measureApp(options(app))
    XCTAssertTrue(Processes.running(in: app).isEmpty)
  }

  func testFailsAndCleansUpWhenNoWindowAppears() throws {
    let app = try fixture(["NoWindow": 1])
    XCTAssertThrowsError(try measureApp(options(app, windowTimeout: 2)))
    XCTAssertTrue(Processes.running(in: app).isEmpty)
  }

  func testRefusesAnAppThatIsAlreadyRunning() throws {
    let app = try fixture([:])
    let running = Process()
    running.executableURL = app.appending(path: "Contents/MacOS/BenchFixture")
    try running.run()
    defer { running.terminate() }
    XCTAssertThrowsError(try measureApp(options(app)))
    XCTAssertTrue(running.isRunning)
  }

  func testRefusesSomethingThatIsNotAnApp() {
    XCTAssertThrowsError(try measureApp(options(folder)))
  }
}
