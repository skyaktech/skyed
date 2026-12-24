import XCTest

@testable import SkyedCore

final class SavingTests: XCTestCase {
  private var folder: URL!
  private var file: URL!

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory.appending(path: "save-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    file = folder.appending(path: "notes.txt")
    try Data("old".utf8).write(to: file)
  }

  override func tearDownWithError() throws {
    try FileManager.default.removeItem(at: folder)
  }

  @discardableResult
  private func run(_ tool: String, _ arguments: String...) throws -> String {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(filePath: tool)
    process.arguments = arguments
    process.standardOutput = output
    try process.run()
    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    XCTAssertEqual(process.terminationStatus, 0, "\(tool) \(arguments)")
    return text
  }

  /// Saves over whatever is there now.
  @discardableResult
  private func save(_ text: String = "new", to url: URL? = nil) throws -> FileVersion {
    let url = url ?? file!
    return try TextFile.save(text, as: .utf8, to: url, replacing: FileVersion(of: url))
  }

  private func contents(_ url: URL? = nil) throws -> String {
    try String(contentsOf: url ?? file, encoding: .utf8)
  }

  private func names(in folder: URL? = nil) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: (folder ?? self.folder).path).sorted()
  }

  /// The save fails, the file keeps its text, and nothing is left behind.
  private func assertFails(
    _ expected: SaveError, _ text: String = "new", keeps old: String = "old", line: UInt = #line,
    _ save: () throws -> Void
  ) throws {
    let before = try names()
    XCTAssertThrowsError(try save(), line: line) {
      XCTAssertEqual($0 as? SaveError, expected, line: line)
    }
    XCTAssertEqual(try contents(), old, line: line)
    XCTAssertEqual(try names(), before, line: line)
  }

  // MARK: What a save keeps

  func testSavesInEveryEncodingAndLeavesNothingBehind() throws {
    for encoding in TextEncoding.allCases {
      for text in ["é😀\r\n", ""] {
        try TextFile.save(text, as: encoding, to: file, replacing: FileVersion(of: file))
        XCTAssertEqual(try Data(contentsOf: file), encoding.encode(text))
      }
    }
    XCTAssertEqual(try names(), ["notes.txt"])
  }

  func testUneditedFileSavesBackIdentical() throws {
    let bytes = Data([0xFF, 0xFE, 0x0D, 0x00, 0x0A, 0x00, 0xE9, 0x00])
    try bytes.write(to: file)
    let loaded = try TextFile(contentsOf: file)
    guard case .editable(let encoding) = loaded.access else { return XCTFail("read-only") }
    try TextFile.save(loaded.text, as: encoding, to: file, replacing: loaded.version)
    XCTAssertEqual(try Data(contentsOf: file), bytes)
  }

  func testKeepsPermissions() throws {
    try run("/bin/chmod", "+a", "everyone allow execute", file.path)
    for mode in ["600", "640", "755", "666"] {
      try run("/bin/chmod", mode, file.path)
      let before = try run("/usr/bin/stat", "-f", "%Sp %u %g", file.path)
      try save()
      XCTAssertEqual(try run("/usr/bin/stat", "-f", "%Sp %u %g", file.path), before)
      XCTAssertTrue(try run("/bin/ls", "-le", file.path).contains("everyone allow execute"))
    }
    XCTAssertEqual(try contents(), "new")
  }

  private func accessList(_ url: URL) throws -> [Substring] {
    try run("/bin/ls", "-le", url.path).split(separator: "\n").dropFirst().map { $0 }
  }

  func testFolderDoesNotChangeTheAccessList() throws {
    let inherited = folder.appending(path: "inherited.txt")
    try run("/bin/chmod", "+a", "everyone allow read,file_inherit", folder.path)
    try save(to: inherited)
    let usual = folder.appending(path: "usual.txt")
    try run("/usr/bin/touch", usual.path)
    XCTAssertEqual(try accessList(inherited), try accessList(usual))
    XCTAssertEqual(try accessList(inherited).count, 1)
    try run("/bin/chmod", "+a", "everyone allow execute", inherited.path)
    for url in [file!, inherited] {
      let before = try accessList(url)
      try save(to: url)
      XCTAssertEqual(try accessList(url), before)
    }
    XCTAssertEqual(try accessList(file), [])
  }

  /// The file that gets swapped in must not inherit this, or it could be neither moved nor deleted.
  func testFolderWhoseNewFilesCannotBeDeleted() throws {
    try run("/bin/chmod", "+a", "everyone deny delete,file_inherit", folder.path)
    try save()
    XCTAssertEqual(try contents(), "new")
    let new = folder.appending(path: "new.txt")
    try save(to: new)
    XCTAssertEqual(try contents(new), "new")
    XCTAssertEqual(try accessList(new).count, 1)
    XCTAssertEqual(try names(), ["new.txt", "notes.txt"])
    try run("/bin/chmod", "-N", new.path, folder.path)
  }

  /// Files in /tmp belong to the group wheel. Most users aren't in it, so they can't keep it.
  func testGroupThatCannotBeKeptGivesNobodyElseAccess() throws {
    let other = URL(filePath: "/private/tmp/skyed-\(UUID().uuidString)")
    try Data("old".utf8).write(to: other)
    try run("/bin/mv", other.path, file.path)
    try run("/bin/chmod", "664", file.path)
    let group = try run("/usr/bin/stat", "-f", "%g", file.path)
    try save()
    let kept = try run("/usr/bin/stat", "-f", "%g", file.path) == group
    XCTAssertEqual(try run("/usr/bin/stat", "-f", "%Lp", file.path), kept ? "664\n" : "604\n")
  }

  func testKeepsExtendedAttributes() throws {
    let quarantine = "0083;65a1b2c3;Safari;0F1E2D3C-0000-4000-8000-000000000000"
    try run("/usr/bin/xattr", "-w", "com.apple.quarantine", quarantine, file.path)
    try run("/usr/bin/xattr", "-w", "tech.skyak.test", "kept", file.path)
    try run("/usr/bin/xattr", "-w", "com.apple.ResourceFork", "fork", file.path)
    try save()
    XCTAssertEqual(try run("/usr/bin/xattr", "-p", "tech.skyak.test", file.path), "kept\n")
    XCTAssertEqual(try run("/usr/bin/xattr", "-p", "com.apple.ResourceFork", file.path), "fork\n")
    XCTAssertEqual(
      try run("/usr/bin/xattr", "-p", "com.apple.quarantine", file.path), quarantine + "\n")
    XCTAssertEqual(try contents(), "new")
  }

  func testKeepsCreationDateButNotModificationDate() throws {
    let old = Date(timeIntervalSince1970: 1_000_000_000)
    let older = old - 1_000
    try FileManager.default.setAttributes(
      [.creationDate: older, .modificationDate: old], ofItemAtPath: file.path)
    let start = Date()
    try save()
    let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
    XCTAssertEqual(attributes[.creationDate] as? Date, older)
    XCTAssertGreaterThan(try XCTUnwrap(attributes[.modificationDate] as? Date), start - 1)
  }

  func testKeepsSymlinks() throws {
    let other = folder.appending(path: "other")
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    let link = other.appending(path: "link")
    let second = folder.appending(path: "second")
    try FileManager.default.createSymbolicLink(
      atPath: link.path, withDestinationPath: "../notes.txt")
    try FileManager.default.createSymbolicLink(at: second, withDestinationURL: link)
    try save("through links", to: second)
    XCTAssertEqual(try contents(), "through links")
    XCTAssertEqual(
      try FileManager.default.destinationOfSymbolicLink(atPath: link.path), "../notes.txt")
    XCTAssertEqual(
      try FileManager.default.destinationOfSymbolicLink(atPath: second.path), link.path)
    XCTAssertEqual(try names(in: other), ["link"])
  }

  func testFindsTheSameFileThroughSymlinks() throws {
    let files = FileManager.default
    let sub = folder.appending(path: "real/sub")
    try files.createDirectory(at: sub, withIntermediateDirectories: true)
    try files.createSymbolicLink(at: folder.appending(path: "link"), withDestinationURL: sub)
    try files.createSymbolicLink(
      atPath: folder.appending(path: "dangling").path, withDestinationPath: "new.txt")
    func path(_ name: String) throws -> String {
      try TextFile.path(of: URL(filePath: "\(folder.path)/\(name)"))
    }
    for missing in [true, false] {
      XCTAssertEqual(try path("link/a.txt"), try path("real/sub/a.txt"))
      XCTAssertEqual(try path("link/../b.txt"), try path("real/b.txt"))
      XCTAssertNotEqual(try path("link/../b.txt"), try path("b.txt"))
      XCTAssertEqual(try path("dangling"), try path("new.txt"))
      guard missing else { break }
      for name in ["real/sub/a.txt", "real/b.txt", "b.txt", "new.txt"] {
        try Data().write(to: folder.appending(path: name))
      }
    }
    XCTAssertEqual(try TextFile.path(of: URL(filePath: "/skyed-missing")), "/skyed-missing")
    XCTAssertThrowsError(try path("missing/a.txt")) {
      XCTAssertEqual($0 as? SaveError, .missingFolder)
    }
  }

  func testSymlinkToAMissingFileCreatesThatFile() throws {
    let other = folder.appending(path: "other")
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    let link = other.appending(path: "link")
    let second = folder.appending(path: "second")
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "../made")
    try FileManager.default.createSymbolicLink(at: second, withDestinationURL: link)
    try save(to: second)
    XCTAssertEqual(try contents(folder.appending(path: "made")), "new")
    XCTAssertEqual(try names(), ["made", "notes.txt", "other", "second"])
    XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), "../made")
  }

  func testKeepsTheNameWhenTheCaseDiffers() throws {
    let upper = folder.appending(path: "NOTES.txt")
    try XCTSkipUnless(
      FileManager.default.fileExists(atPath: upper.path), "This disk tells n from N.")
    try save(to: upper)
    XCTAssertEqual(try names(), ["notes.txt"])
    XCTAssertEqual(try contents(), "new")
  }

  func testNewFileGetsTheUsualPermissions() throws {
    let new = folder.appending(path: "new.txt")
    let usual = folder.appending(path: "usual.txt")
    try save(to: new)
    try run("/usr/bin/touch", usual.path)
    XCTAssertEqual(try contents(new), "new")
    XCTAssertEqual(
      try run("/usr/bin/stat", "-f", "%Sp %u %g", new.path),
      try run("/usr/bin/stat", "-f", "%Sp %u %g", usual.path))
  }

  // MARK: Saves that fail

  /// After every kill the file must hold one complete save, never a part of it.
  func testKilledMidSave() throws {
    let size = 4_000_000
    let complete = ["a", "b"].map { Data(String(repeating: $0, count: size).utf8) }
    try complete[0].write(to: file)
    try run("/bin/chmod", "640", file.path)
    try run("/usr/bin/xattr", "-w", "tech.skyak.test", "kept", file.path)
    for round in 0..<40 {
      let process = Process()
      let output = Pipe()
      process.executableURL = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        .appending(path: "SaveFixture")
      process.arguments = [file.path, "\(size)"]
      process.standardOutput = output
      try process.run()
      XCTAssertEqual(output.fileHandleForReading.availableData, Data("ready\n".utf8))
      usleep(UInt32(round) * 500)
      XCTAssertTrue(process.isRunning, "It stopped before it was killed.")
      kill(process.processIdentifier, SIGKILL)
      process.waitUntilExit()
      XCTAssertTrue(complete.contains(try Data(contentsOf: file)), "round \(round)")
      XCTAssertEqual(try run("/usr/bin/stat", "-f", "%Lp", file.path), "640\n")
      XCTAssertEqual(try run("/usr/bin/xattr", "-p", "tech.skyak.test", file.path), "kept\n")
    }
    // A new file that never got swapped in shows that a kill came in the middle of a save.
    XCTAssertGreaterThan(try names().count, 1)
    try save()
    XCTAssertEqual(try contents(), "new")
  }

  func testFullDisk() throws {
    let image = folder.appending(path: "disk.dmg").path
    let disk = folder.appending(path: "disk")
    try FileManager.default.createDirectory(at: disk, withIntermediateDirectories: true)
    try run(
      "/usr/bin/hdiutil", "create", "-quiet", "-size", "4m", "-fs", "HFS+", "-layout", "NONE",
      image)
    try run(
      "/usr/bin/hdiutil", "attach", "-quiet", "-nobrowse", "-mountpoint", disk.path, image)
    defer {
      XCTAssertNoThrow(try run("/usr/bin/hdiutil", "detach", "-quiet", "-force", disk.path))
    }
    let file = disk.appending(path: "notes.txt")
    try save("old", to: file)
    let version = try FileVersion(of: file)
    let before = try names(in: disk)
    let tooBig = String(repeating: "x", count: 8_000_000)
    XCTAssertThrowsError(try save(tooBig, to: file)) {
      XCTAssertEqual($0 as? SaveError, .diskFull)
    }
    XCTAssertEqual(try contents(file), "old")
    XCTAssertEqual(try FileVersion(of: file), version)
    XCTAssertEqual(try names(in: disk), before)
    try save(to: file)
    XCTAssertEqual(try contents(file), "new")
  }

  func testReadOnlyFile() throws {
    try run("/bin/chmod", "444", file.path)
    try assertFails(.readOnly) { try save() }
    XCTAssertEqual(try run("/usr/bin/stat", "-f", "%Lp", file.path), "444\n")
  }

  func testLockedFile() throws {
    for flag in ["uchg", "uappnd"] {
      try run("/usr/bin/chflags", flag, file.path)
      try assertFails(.readOnly) { try save() }
      try run("/usr/bin/chflags", "no\(flag)", file.path)
    }
  }

  func testFileThatMayNotBeReplaced() throws {
    try run("/bin/chmod", "+a", "everyone deny delete", file.path)
    try assertFails(.readOnly) { try save() }
    try run("/bin/chmod", "-N", file.path)
  }

  func testReadOnlyFolder() throws {
    try run("/bin/chmod", "555", folder.path)
    try assertFails(.readOnly) { try save() }
    try assertFails(.readOnly) { try save(to: folder.appending(path: "new.txt")) }
    try run("/bin/chmod", "755", folder.path)
  }

  func testMissingFolder() throws {
    try assertFails(.missingFolder) { try save(to: folder.appending(path: "gone/notes.txt")) }
    try assertFails(.missingFolder) { try save(to: file.appending(path: "notes.txt")) }
    let other = folder.appending(path: "other")
    let moved = other.appending(path: "notes.txt")
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    let version = try save(to: moved)
    try FileManager.default.removeItem(at: other)
    try assertFails(.missingFolder) {
      _ = try TextFile.save("new", as: .utf8, to: moved, replacing: version)
    }
  }

  func testPlacesThatCannotHoldAFile() throws {
    try assertFails(.other(EISDIR)) { try save(to: folder) }
    let loop = folder.appending(path: "loop")
    try FileManager.default.createSymbolicLink(at: loop, withDestinationURL: loop)
    try assertFails(.other(ELOOP)) { try save(to: loop) }
    try assertFails(.other(ELOOP)) {
      _ = try TextFile.save("new", as: .utf8, to: loop, replacing: .missing)
    }
  }

  // MARK: Files that another app changed

  private func assertNoticesChange(
    now: String, line: UInt = #line, _ change: () throws -> Void
  ) throws {
    let version = try TextFile(contentsOf: file).version
    try change()
    try assertFails(.changedOnDisk, keeps: now, line: line) {
      _ = try TextFile.save("mine", as: .utf8, to: file, replacing: version)
    }
  }

  func testFileThatChangedOnDisk() throws {
    try assertNoticesChange(now: "abc") {  // The same size and the same file, written in place.
      let handle = try FileHandle(forWritingTo: file)
      try handle.write(contentsOf: Data("abc".utf8))
      try handle.close()
    }
    try assertNoticesChange(now: "swapped") {
      try Data("swapped".utf8).write(to: file, options: .atomic)
    }
    // Replaced by an older file, with the same size and dates.
    try assertNoticesChange(now: "twinned") {
      let twin = folder.appending(path: "twin")
      try Data("twinned".utf8).write(to: twin)
      try run("/usr/bin/touch", "-r", file.path, twin.path)
      try run("/bin/mv", twin.path, file.path)
    }
    // Asked, and the answer was to overwrite it.
    try save("mine")
    XCTAssertEqual(try contents(), "mine")
  }

  func testFileThatChangedDuringTheSave() throws {
    let version = try FileVersion(of: file)
    try assertFails(.changedOnDisk, keeps: "theirs") {
      _ = try TextFile.save("mine", as: .utf8, to: file, replacing: version) {
        XCTAssertEqual(try? names().count, 2, "The new file isn't there yet.")
        try? Data("theirs".utf8).write(to: file)
      }
    }
  }

  func testFileThatWasDeletedOrCreated() throws {
    let version = try FileVersion(of: file)
    try FileManager.default.removeItem(at: file)
    XCTAssertEqual(try FileVersion(of: file), .missing)
    XCTAssertThrowsError(try TextFile.save("mine", as: .utf8, to: file, replacing: version)) {
      XCTAssertEqual($0 as? SaveError, .changedOnDisk)
    }
    XCTAssertEqual(try names(), [])
    try Data("theirs".utf8).write(to: file)
    try assertFails(.changedOnDisk, keeps: "theirs") {
      _ = try TextFile.save("mine", as: .utf8, to: file, replacing: .missing)
    }
  }

  func testSavingTwiceIsNotAChange() throws {
    var version = try TextFile(contentsOf: file).version
    for text in ["one", "two", "three"] {
      version = try TextFile.save(text, as: .utf8, to: file, replacing: version)
      XCTAssertEqual(version, try FileVersion(of: file))
    }
    XCTAssertEqual(try contents(), "three")
  }

  /// macOS adds attributes when a file is only opened, so these must not ask about overwriting.
  func testNewAttributesAndPermissionsAreNotAChange() throws {
    let version = try TextFile(contentsOf: file).version
    try run("/usr/bin/xattr", "-w", "tech.skyak.test", "kept", file.path)
    try run("/bin/chmod", "600", file.path)
    try TextFile.save("new", as: .utf8, to: file, replacing: version)
    XCTAssertEqual(try contents(), "new")
  }

  func testErrorsExplainThemselves() {
    let expected: [(SaveError, String)] = [
      (.changedOnDisk, "changed"), (.readOnly, "permission"), (.missingFolder, "folder"),
      (.diskFull, "full"), (.other(EIO), "Input/output error"),
    ]
    for (error, word) in expected {
      XCTAssertTrue(error.localizedDescription.contains(word), error.localizedDescription)
    }
  }
}
