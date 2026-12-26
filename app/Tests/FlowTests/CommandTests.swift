import Driver
import Foundation
import Testing

/// These run the real `skyed`, which brings the app to the front for a moment. They run one at a time,
/// because only one copy of Skyed can be in front.
@Suite(.serialized) final class CommandTests {
  private let skyed: Skyed
  init() throws { skyed = try Skyed() }
  deinit { skyed.delete() }

  private let done = Skyed.Finished()
  /// Skyed waits for this file before it quits, so that a test can count its processes first.
  private var counted: URL { skyed.folder.appending(path: "counted") }

  // MARK: Flow 2

  @Test func flow2ASecondCallUsesTheRunningApp() throws {
    let first = try skyed.file("first.txt", Data("one".utf8))
    _ = try skyed.file("second.txt", Data("two".utf8))
    let seen = try skyed.run([
      .seeFile("first.txt"), .type("a"), .see(.window), .seeFile("second.txt"), .press("cmd+w"),
      .seeFile("first.txt"), .press("cmd+s"), .see(.window), .wait(path: counted.path),
    ]) {
      try #expect(skyed.command("first.txt") == done)
      let running = try skyed.processes()
      #expect(running.count == 1)
      try skyed.wait(until: 2)
      try #expect(skyed.command("second.txt") == done)
      try #expect(skyed.processes() == running)
      try Data().write(to: counted)
    }
    #expect(seen.map(\.tabs.count) == [0, 0, 2, 0, 0])
    #expect(seen[2].text == "two")
    #expect(seen[3].text == "aone", "The running app still has the edit")
    try #expect(Data(contentsOf: first) == Data("aone".utf8))
  }

  @Test func tenCallsInARowLeaveOneDockIcon() throws {
    let names = (1...10).map { "\($0).txt" }
    for name in names { _ = try skyed.file(name, Data(name.utf8)) }
    let seen = try skyed.run([.seeFile("10.txt"), .wait(path: counted.path)]) {
      for name in names { try #expect(skyed.command(name) == done) }
      try #expect(skyed.processes().count == 1)
      try Data().write(to: counted)
    }
    #expect(seen[0].windows == 1)
    #expect(seen[0].tabs == names)
    #expect(seen[0].text == "10.txt")
  }

  /// None of its windows is visible then.
  @Test func aHiddenSkyedAlsoOpensATab() throws {
    for name in ["a.txt", "b.txt"] { _ = try skyed.file(name, Data("text".utf8)) }
    let seen = try skyed.run([
      .seeFile("a.txt"), .press("cmd+h"), .see(.noWindow), .seeFile("b.txt"),
    ]) {
      try #expect(skyed.command("a.txt") == done)
      try skyed.wait(until: 2)
      try #expect(skyed.command("b.txt") == done)
    }
    #expect(seen[2].windows == 1)
    #expect(seen[2].tabs == ["a.txt", "b.txt"])
  }

  // MARK: Lines

  @Test func opensAFileAtALine() throws {
    let lines = (1...5000).map { "line \($0)\r\n" }
    _ = try skyed.file("long.txt", Data(lines.joined().utf8))
    _ = try skyed.file("short.txt", Data("a\nb".utf8))
    _ = try skyed.file("zero.txt", Data("a\nb".utf8))
    let seen = try skyed.run([
      .seeFile("long.txt"), .press("cmd+w"), .seeFile("short.txt"), .press("cmd+w"),
      .seeFile("zero.txt"),
    ]) {
      try #expect(skyed.command("zero.txt:0", "short.txt:99", "long.txt:4321") == done)
    }
    #expect(seen[0].cursor == lines.prefix(4320).joined().utf16.count)
    #expect(seen[0].cursorIsVisible)
    #expect(seen[1].cursor == 2, "A line past the end is the last one")
    #expect(seen[2].cursor == 0)
  }

  @Test func goesToALineInAFileThatIsAlreadyOpen() throws {
    _ = try skyed.file("a.txt", Data("one\ntwo\nthree\n".utf8))
    _ = try skyed.file("b.txt", Data())
    let seen = try skyed.run([
      .seeFile("b.txt"), .press("cmd+w"), .seeFile("a.txt"),
    ]) {
      try #expect(skyed.command("a.txt:2") == done)
      try #expect(skyed.command("a.txt:3") == done)
      try #expect(skyed.command("a.txt") == done)
      try #expect(skyed.command("b.txt") == done)
    }
    #expect(seen[1].windows == 1)
    #expect(seen[1].tabs == [])
    #expect(seen[1].cursor == 8, "Without a line, the cursor stays")
  }

  // MARK: Names that don't exist yet

  @Test func aNewNameIsCreatedBySaving() throws {
    let file = skyed.folder.appending(path: "new é #1?.txt")
    let seen = try skyed.run([
      .seeFile("new é #1?.txt"), .type("hi"), .press("cmd+s"), .see(.window),
    ]) {
      try #expect(skyed.command("new é #1?.txt") == done)
      #expect(!FileManager.default.fileExists(atPath: file.path))
    }
    #expect(seen[0].text == "")
    #expect(!seen[0].isEdited)
    #expect(!seen[1].isEdited)
    try #expect(Data(contentsOf: file) == Data("hi".utf8))
  }

  @Test func aNewFileCanBeSavedEmpty() throws {
    _ = try skyed.run([.seeFile("new.txt"), .press("cmd+s"), .see(.window)]) {
      try #expect(skyed.command("new.txt") == done)
    }
    try #expect(Data(contentsOf: skyed.folder.appending(path: "new.txt")) == Data())
  }

  @Test func aNewFileThatIsNotSavedIsNotCreated() throws {
    _ = try skyed.run([.seeFile("new.txt"), .press("cmd+q")]) {
      try #expect(skyed.command("new.txt") == done)
    }
    #expect(!FileManager.default.fileExists(atPath: skyed.folder.appending(path: "new.txt").path))
  }

  @Test func aNewNameDoesNotOverwriteWhatAnotherAppCreated() throws {
    let file = skyed.folder.appending(path: "new.txt")
    let seen = try skyed.run([
      .seeFile("new.txt"), .type("ours"), .write("theirs", path: file.path), .press("cmd+s"),
      .see(.alert), .click("Cancel"), .see(.window),
    ]) {
      try #expect(skyed.command("new.txt") == done)
    }
    #expect(seen[2].text == "ours")
    #expect(seen[2].isEdited)
    #expect(try Data(contentsOf: file) == Data("theirs".utf8))
  }

  /// `link/../new.txt` is next to the folder that the link leads to, and not next to the link.
  @Test func findsNewFilesThroughLinks() throws {
    let files = FileManager.default
    let sub = skyed.folder.appending(path: "real/sub")
    try files.createDirectory(at: sub, withIntermediateDirectories: true)
    try files.createSymbolicLink(
      at: skyed.folder.appending(path: "link"), withDestinationURL: sub)
    try files.createSymbolicLink(
      atPath: skyed.folder.appending(path: "dangling").path, withDestinationPath: "last.txt")
    let seen = try skyed.run([.seeFile("last.txt")]) {
      try #expect(skyed.command("new.txt", "link/../new.txt") == done)  // Two files.
      try #expect(skyed.command("real/sub/a.txt", "link/a.txt") == done)  // One file.
      try #expect(skyed.command("last.txt", "dangling") == done)  // One file.
    }
    #expect(seen[0].tabs.count == 4)
  }

  // MARK: The command itself

  @Test func startsSkyedWithoutAFile() throws {
    let link = skyed.folder.appending(path: "link")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: skyed.command)
    let called = skyed.folder.appending(path: "called")
    // If the second call opened another dialog, that one would still be there after cancelling. Skyed can
    // get that call after the command is done. If it came after cancelling, a new dialog would be right.
    _ = try skyed.run([
      .see(.dialog), .wait(path: called.path), .seeDialogAgain, .cancel, .quit,
    ]) {
      try #expect(skyed.command(through: link) == done, "Also works through a link")
      try #expect(skyed.command() == done)
      try #expect(skyed.processes().count == 1)
      try Data().write(to: called)
    }
  }

  @Test func mistakesAreShownInTheTerminal() throws {
    try #expect(
      skyed.command("missing/a.txt", "Skyed.app")
        == .init(
          status: 1,
          errors: "skyed: missing/a.txt: The folder doesn't exist.\n"
            + "skyed: Skyed.app: This is a folder. Skyed only opens files.\n"))
    let option = try skyed.command("--wat")
    #expect(option.status == 2)
    #expect(option.errors.contains("usage: skyed"))
    let help = try skyed.command("--help")
    #expect(help.status == 0)
    #expect(help.output.contains("usage: skyed"))
    try #expect(skyed.processes().isEmpty)
  }

  // MARK: The tests themselves

  /// macOS goes through every app of this name when Skyed starts. Thousands of deleted copies made
  /// the real one start 0.2 seconds later.
  @Test func deletedCopiesAreForgotten() throws {
    let copy = try Skyed()
    do {
      defer { copy.delete() }
      let file = try copy.file("a.txt", Data("a".utf8))
      _ = try copy.open([file], [.seeFile("a.txt")])
      try #expect(copy.isRegistered())
    }
    try #expect(!copy.isRegistered())
  }
}
