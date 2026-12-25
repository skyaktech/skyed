import Driver
import Foundation
import Testing

/// Closing, quitting and saving never lose text without asking.
@Suite final class NoSurprisesTests {
  private let skyed: Skyed
  init() throws { skyed = try Skyed() }
  deinit { skyed.delete() }

  private func text(_ file: URL) throws -> String { try String(contentsOf: file, encoding: .utf8) }

  // MARK: Flow 3

  @Test func flow3ClosingTheLastWindowQuits() throws {
    let files = try ["a.txt", "b.txt"].map { try skyed.file($0, Data("text".utf8)) }
    let seen = try skyed.open(
      files, [.see(.window), .press("cmd+w"), .see(.window), .press("cmd+w"), .quit])
    #expect(seen.map(\.tabs.count) == [2, 0], "One file has no tab bar")
  }

  @Test func cancellingTheFirstDialogQuits() throws {
    _ = try skyed.open([], [.see(.dialog), .cancel, .quit])
  }

  @Test func cancellingTheDialogWithAWindowOpenDoesNotQuit() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open(
      [file], [.see(.window), .press("cmd+o"), .cancel, .see(.window), .type("a"), .see(.window)])
    #expect(seen[2].text == "atext")
  }

  /// In both orders, because the alert is the last window for a moment.
  @Test(arguments: [false, true])
  func aRefusedFileDoesNotCloseTheOthers(_ reversed: Bool) throws {
    let binary = try skyed.file("binary.txt", Data([0, 1]))
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open(
      reversed ? [file, binary] : [binary, file],
      [.see(.alert), .click("OK"), .see(.window), .type("a"), .see(.window)])
    #expect(seen[2].text == "atext")
  }

  @Test func closingTheLastWindowBehindTheDialogDoesNotQuit() throws {
    let files = try ["a.txt", "b.txt"].map { try skyed.file($0, Data("text".utf8)) }
    let seen = try skyed.open(
      [files[0]],
      [
        .see(.window), .press("cmd+o"), .see(.dialog), .front("a.txt"), .press("cmd+w"),
        .see(.dialog), .choose(path: files[1].path), .seeFile("b.txt"),
      ])
    #expect(seen[2].windows == 0)
  }

  @Test func aMinimizedWindowIsStillOpen() throws {
    let files = try ["1.txt", "2.txt", "3.txt"].map { try skyed.file($0, Data("text".utf8)) }
    let seen = try skyed.open(
      [files[0]],
      [
        .seeFile("1.txt"), .press("cmd+o"), .choose(path: files[1].path), .seeFile("2.txt"),
        .moveTabOut, .minimize("1.txt"), .front("2.txt"), .press("cmd+w"), .see(.noWindow),
        .press("cmd+o"), .choose(path: files[2].path), .seeFile("3.txt"),
      ])
    #expect(seen.last?.windows == 1)
    #expect(seen.last?.tabs == [], "It doesn't open in a window that is minimized")
  }

  // MARK: Flow 4

  @Test(arguments: ["cmd+w", "cmd+q"])
  func flow4ClosingWithUnsavedChangesAsksFirst(_ keys: String) throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .type("a"), .press(keys), .see(.alert), .click("Cancel"), .see(.window),
        .type("b"), .press(keys), .see(.alert), .click("Don’t Save"), .quit,
      ])
    #expect(seen[1].alert?.contains("notes.txt") == true)
    #expect(seen[2].text == "atext")
    #expect(seen[2].isEdited)
    #expect(seen[3].text == "abtext", "Cancelling leaves a window that still works")
    #expect(try text(file) == "text")
  }

  @Test(arguments: ["cmd+w", "cmd+q"])
  func savesBeforeClosing(_ keys: String) throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    _ = try skyed.open(
      [file],
      [.see(.window), .type("a"), .press(keys), .see(.alert), .click("Save"), .quit])
    #expect(try text(file) == "atext")
  }

  @Test func answersWithKeys() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let other = try skyed.file("other.txt", Data("other".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .type("a"), .press("cmd+w"), .see(.alert), .press("escape"), .see(.window),
        .press("cmd+o"), .choose(path: other.path), .seeFile("other.txt"), .type("b"),
        .press("cmd+w"), .see(.alert), .press("cmd+d"), .seeFile("notes.txt"),
        .press("cmd+w"), .see(.alert), .click("Save"), .quit,
      ])
    #expect(seen[1].defaultButton == "Save")
    #expect(seen[2].isEdited)
    #expect(try text(other) == "other")
    #expect(try text(file) == "atext")
  }

  @Test func doesNotAskWhenEveryEditIsUndoneOrSaved() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let other = try skyed.file("other.txt", Data("other".utf8))
    _ = try skyed.open(
      [file],
      [
        .see(.window), .type("a"), .press("cmd+z"), .press("cmd+o"), .choose(path: other.path),
        .seeFile("other.txt"), .type("a"), .press("cmd+s"), .press("cmd+q"), .quit,
      ])
    #expect(try text(file) == "text")
    #expect(try text(other) == "aother")
  }

  /// Cancelling at any window keeps all of them, also the ones already answered with Don't Save.
  @Test func quittingAsksForEveryWindow() throws {
    let files = try ["1.txt", "2.txt", "3.txt"].map { try skyed.file($0, Data("text".utf8)) }
    let seen = try skyed.open(
      [files[0]],
      [
        .seeFile("1.txt"), .type("a"),
        .press("cmd+o"), .choose(path: files[1].path), .seeFile("2.txt"), .moveTabOut,
        .press("cmd+o"), .choose(path: files[2].path), .seeFile("3.txt"), .moveTabOut, .type("a"),
        .press("cmd+q"), .see(.alert), .click("Don’t Save"), .see(.alert), .click("Cancel"),
        .see(.window),
        .press("cmd+q"), .see(.alert), .click("Save"), .see(.alert), .click("Save"), .quit,
      ])
    #expect(Set(seen[3...4].map(\.title)) == ["1.txt", "3.txt"])
    #expect(seen[5].windows == 3)
    #expect(Set(seen[6...7].map(\.title)) == ["1.txt", "3.txt"])
    #expect(try files.map(text) == ["atext", "text", "atext"])
  }

  /// While Skyed asks about one window, the others still work.
  private func quitWithTwoEditedWindows(_ steps: [Step]) throws -> (seen: [Seen], files: [URL]) {
    let files = try ["1.txt", "2.txt"].map { try skyed.file($0, Data("text".utf8)) }
    let seen = try skyed.open(
      [files[0]],
      [
        .seeFile("1.txt"), .type("a"), .press("cmd+o"), .choose(path: files[1].path),
        .seeFile("2.txt"), .moveTabOut, .type("a"), .press("cmd+q"), .see(.alert),
      ] + steps)
    #expect(seen[2].alert?.contains("1.txt") == true)
    return (seen, files)
  }

  @Test(arguments: ["Save", "Don’t Save"])
  func asksAgainAboutTypingWhileQuitting(_ answer: String) throws {
    let (seen, files) = try quitWithTwoEditedWindows([
      .click(answer), .see(.alert), .front("1.txt"), .type("b"), .click("Don’t Save"),
      .see(.alert), .click("Save"), .quit,
    ])
    #expect(seen[4].alert?.contains("1.txt") == true)
    #expect(try files.map(text) == ["abtext", "text"])
  }

  @Test func closingAWindowWhileQuittingAsksOnce() throws {
    let (seen, _) = try quitWithTwoEditedWindows([
      .front("2.txt"), .press("cmd+w"), .see(.alert), .front("1.txt"), .click("Don’t Save"),
      .front("2.txt"), .click("Cancel"), .see(.window), .type("b"), .see(.window),
    ])
    #expect(seen[3].alert?.contains("2.txt") == true)
    #expect(seen[5].windows == 2)
    #expect(seen[5].text == "abtext")
  }

  /// An accent, or Japanese, that isn't finished yet.
  @Test(arguments: ["cmd+w", "cmd+q"])
  func unfinishedInputIsAnUnsavedChange(_ keys: String) throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    _ = try skyed.open(
      [file],
      [.see(.window), .compose("に"), .press(keys), .see(.alert), .click("Save"), .quit])
    #expect(try text(file) == "にtext")
  }

  @Test func quittingTwiceAsksOnce() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .type("a"), .press("cmd+w"), .see(.alert), .press("cmd+q"),
        .press("cmd+q"), .click("Cancel"), .see(.window), .type("b"), .see(.window),
      ])
    #expect(seen[3].text == "abtext")
  }

  @Test(arguments: ["cmd+w", "cmd+q"])
  func staysOpenWhenSavingFails(_ keys: String) throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .type("a"), .press(keys), .see(.alert), .click("Save"), .see(.alert),
        .click("OK"), .see(.window), .type("b"), .see(.window),
      ])
    #expect(seen[2].alert?.contains("can’t be saved") == true)
    #expect(seen[4].text == "abtext")
    #expect(seen[4].isEdited)
    #expect(try text(file) == "text")
  }

  // MARK: Flow 5

  @Test func flow5AsksBeforeOverwritingWhatAnotherAppSaved() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let steps: [Step] = [
      .see(.window), .type("a"), .write("theirs", path: file.path), .press("cmd+s"),
      .see(.alert), .click("Cancel"), .see(.window),
    ]
    let seen = try skyed.open([file], steps)
    #expect(seen[1].alert?.contains("Another app changed “notes.txt”.") == true)
    #expect(seen[1].defaultButton == nil, "Return doesn't overwrite")
    #expect(seen[2].text == "atext")
    #expect(seen[2].isEdited)
    #expect(try text(file) == "theirs")

    try Data("text".utf8).write(to: file)
    let again = try skyed.open(
      [file],
      steps + [
        .press("cmd+s"), .see(.alert), .click("Save Anyway"), .see(.window), .type("b"),
        .press("cmd+s"), .see(.window),
      ])
    #expect(!again[4].isEdited)
    #expect(!again[5].isEdited, "The next save doesn't ask")
    #expect(try text(file) == "abtext")
  }

  @Test func asksAgainIfTheFileChangesWhileAsking() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .type("a"), .write("theirs", path: file.path), .press("cmd+s"),
        .see(.alert), .write("newer", path: file.path), .click("Save Anyway"), .see(.alert),
        .click("Cancel"), .see(.window),
      ])
    #expect(seen[3].isEdited)
    #expect(try text(file) == "newer")
  }

  @Test func asksBeforeSavingAFileThatWasDeleted() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .type("a"), .delete(path: file.path), .press("cmd+s"), .see(.alert),
        .click("Save Anyway"), .see(.window),
      ])
    #expect(seen[1].alert?.contains("Another app moved or deleted “notes.txt”.") == true)
    #expect(!seen[2].isEdited)
    #expect(try text(file) == "atext")
  }

  @Test(arguments: ["cmd+w", "cmd+q"])
  func asksBeforeOverwritingWhileClosing(_ keys: String) throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .type("a"), .write("theirs", path: file.path),
        .press(keys), .see(.alert), .click("Save"), .see(.alert), .click("Cancel"), .see(.window),
        .press(keys), .see(.alert), .click("Save"), .see(.alert), .click("Save Anyway"), .quit,
      ])
    #expect(seen[2].alert?.contains("Another app changed") == true)
    #expect(seen[3].text == "atext")
    #expect(seen[3].isEdited)
    #expect(try text(file) == "atext")
  }
}
