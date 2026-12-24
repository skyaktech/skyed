import Driver
import Foundation
import Testing

/// These launch the real app, so they need a logged-in Mac. It stays in the background.
@Suite final class OneWindowTests {
  private let skyed: Skyed
  init() throws { skyed = try Skyed() }
  deinit { skyed.delete() }

  // MARK: Flow 1

  @Test func flow1OpenEditSaveReopen() throws {
    let file = try skyed.file("notes.txt", Data("one\ntwo\n".utf8))
    let first = try skyed.open(
      [file],
      [
        .see(.window), .type("new "), .see(.window), .press("cmd+s"), .see(.window),
        .press("cmd+q"),
      ])
    #expect(first[0].title == "notes.txt")
    #expect(first[0].text == "one\ntwo\n")
    #expect(first.map(\.isEdited) == [false, true, false])
    #expect(try Data(contentsOf: file) == Data("new one\ntwo\n".utf8))

    let second = try skyed.open([file], [.see(.window)])
    #expect(second[0].text == "new one\ntwo\n")
  }

  @Test func savesAgainAfterSaving() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .type("a"), .press("cmd+s"), .type("b"), .press("cmd+s"), .see(.window),
        .press("cmd+z"), .see(.window),
      ])
    #expect(try Data(contentsOf: file) == Data("abtext".utf8))
    #expect(seen[2].text == "atext", "One undo doesn't reach back past a save")
  }

  // MARK: Flow 7

  static let awkward = "\u{FEFF}one\r\ntwo\rthree\n\n👩‍👩‍👧 e\u{301} é \"q\" -- 日本\t \r\nend"

  @Test(arguments: [String.Encoding.utf8, .utf16LittleEndian, .utf16BigEndian])
  func flow7UndoAllTheWayBack(_ encoding: String.Encoding) throws {
    let original = Self.awkward.data(using: encoding)!
    let file = try skyed.file("awkward.txt", original)
    let oldNumber = try fileNumber(file)
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .type("typed"), .press("return"), .press("down"), .press("delete"),
        .press("delete"), .press("cmd+c"), .press("cmd+a"), .press("cmd+x"), .press("cmd+v"),
        .press("cmd+v"), .type("end"), .see(.window),
      ] + Array(repeating: .press("cmd+z"), count: 20) + [
        .see(.window), .press("cmd+shift+z"), .see(.window), .press("cmd+s"), .press("cmd+z"),
        .press("cmd+s"), .see(.window), .press("cmd+q"),
      ])
    let text = String(Self.awkward.unicodeScalars.dropFirst())
    #expect(Array(seen[0].text.utf16) == Array(text.utf16))
    #expect(seen[1].text.components(separatedBy: "typed").count == 3, "Pasted twice")
    #expect(Array(seen[2].text.utf16) == Array(text.utf16))
    #expect(!seen[2].isEdited)
    #expect(!seen[2].canUndo)
    #expect(seen[3].text != text, "Redo works")
    // Skyed has written the redone text and then the original again.
    #expect(try Data(contentsOf: file) == original)
    #expect(try fileNumber(file) != oldNumber)
  }

  /// Every save makes a new file, with a new number.
  private func fileNumber(_ file: URL) throws -> Int {
    try FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as! Int
  }

  /// After a save, the original text is no longer what the file has.
  @Test func undoPastASaveNeedsSavingAgain() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .type("a"), .press("cmd+s"), .press("cmd+z"), .see(.window),
        .press("cmd+s"), .see(.window),
      ])
    #expect(seen[1].text == "text")
    #expect(seen[1].isEdited)
    #expect(try Data(contentsOf: file) == Data("text".utf8))
  }

  // MARK: Editing

  @Test func changesNothingButWhatIsTyped() throws {
    let file = try skyed.file("notes.txt", Data())
    let typed = "\"a\" -- b... teh  (c) 1/2 http://a.b 2+2="
    let seen = try skyed.open([file], [.see(.window), .type(typed), .see(.window)])
    #expect(seen[1].text == typed)
  }

  @Test(arguments: ["\r\n", "\r", "\n"])
  func returnAddsTheLineBreakOfTheFile(_ lineBreak: String) throws {
    let file = try skyed.file("notes.txt", Data("a\(lineBreak)b".utf8))
    _ = try skyed.open(
      [file],
      [
        .see(.window), .press("return"), .press("alt+return"), .press("ctrl+return"),
        .press("cmd+s"), .see(.window),
      ])
    let added = String(repeating: lineBreak, count: 3)
    #expect(try Data(contentsOf: file) == Data("\(added)a\(lineBreak)b".utf8))
  }

  /// Skyed takes a file with a NUL in it for a binary file, so it couldn't open it again.
  @Test func refusesToPasteNUL() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .copy("a\0b"), .press("cmd+v"), .see(.window), .copy("c"),
        .press("cmd+v"), .see(.window),
      ])
    #expect(seen[1].text == "text")
    #expect(seen[2].text == "ctext")
  }

  // MARK: Saving

  @Test func saveAsWritesAnotherFileAndSwitchesToIt() throws {
    let file = try skyed.file("old.txt", Data("\u{FEFF}text".utf8))
    let new = skyed.folder.appending(path: "new.rs")
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .type("a"), .press("cmd+shift+s"), .see(.dialog), .choose(path: new.path),
        .see(.window), .type("b"), .press("cmd+s"), .see(.window),
      ])
    #expect(seen[1].suggestedFile?.hasSuffix(file.path) == true)
    #expect(seen[2].title == "new.rs")
    #expect(!seen[2].isEdited)
    #expect(try Data(contentsOf: file) == Data("\u{FEFF}text".utf8))
    #expect(try Data(contentsOf: new) == Data("\u{FEFF}abtext".utf8))
  }

  @Test func saveAsReplacesAnExistingFile() throws {
    let file = try skyed.file("old.txt", Data("text".utf8))
    let other = try skyed.file("other.txt", Data("other".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+shift+s"), .choose(path: other.path), .see(.window),
        .type("a"), .press("cmd+s"), .see(.window),
      ])
    #expect(seen[1].title == "other.txt")
    #expect(try Data(contentsOf: other) == Data("atext".utf8))
    #expect(try Data(contentsOf: file) == Data("text".utf8))
  }

  @Test func cancellingSaveAsChangesNothing() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open(
      [file],
      [.see(.window), .type("a"), .press("cmd+shift+s"), .cancel, .see(.window)])
    #expect(seen[1].title == "notes.txt")
    #expect(seen[1].text == "atext")
    #expect(seen[1].isEdited)
    #expect(try Data(contentsOf: file) == Data("text".utf8))
  }

  /// Otherwise two windows would have the same file.
  @Test func saveAsRefusesAFileThatIsOpenInAnotherWindow() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let other = try skyed.file("other.txt", Data("other".utf8))
    let seen = try skyed.open(
      [other],
      [
        .see(.window), .press("cmd+o"), .choose(path: file.path), .see(.window),
        .press("cmd+shift+s"), .choose(path: other.path), .see(.alert), .click("OK"),
        .see(.window),
      ])
    #expect(seen[2].alert?.contains("open in another window") == true)
    #expect(seen[3].title == "notes.txt")
    #expect(try Data(contentsOf: other) == Data("other".utf8))
  }

  /// Step 4.3 asks what to do. Until then, neither text may get lost.
  @Test func doesNotOverwriteWhatAnotherAppSaved() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .type("a"), .write("theirs", path: file.path), .press("cmd+s"),
        .see(.alert), .click("OK"), .see(.window),
      ])
    #expect(seen[1].alert?.contains("Another app changed this file.") == true)
    #expect(seen[2].text == "atext")
    #expect(seen[2].isEdited)
    #expect(try Data(contentsOf: file) == Data("theirs".utf8))
  }

  // MARK: Opening

  @Test func opensFromTheDialog() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let other = try skyed.file("other.txt", Data("other".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+o"), .see(.dialog), .choose(path: other.path), .see(.window),
      ])
    #expect(seen[2].title == "other.txt")
    #expect(seen[2].text == "other")
    #expect(seen[2].windows == 2)
  }

  @Test func asksForAFileWhenItStartsWithoutOne() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open([], [.see(.dialog), .choose(path: file.path), .see(.window)])
    #expect(seen[1].text == "text")
  }

  /// Two windows with the same file would overwrite each other's changes.
  @Test func opensAFileOnlyOnce() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let link = skyed.folder.appending(path: "link.txt")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    let seen = try skyed.open([file, link], [.see(.window)])
    #expect(seen[0].windows == 1)
  }

  @Test func readsAFileAgainAfterItsWindowWasClosed() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let other = try skyed.file("other.txt", Data("other".utf8))
    let seen = try skyed.open(
      [other],
      [
        .see(.window), .press("cmd+o"), .choose(path: file.path), .see(.window),
        .press("cmd+w"), .see(.window), .write("new", path: file.path), .press("cmd+o"),
        .choose(path: file.path), .see(.window),
      ])
    #expect(seen.map(\.title) == ["other.txt", "notes.txt", "other.txt", "notes.txt"])
    #expect(seen[3].text == "new")
  }

  @Test func refusesBinaryFiles() throws {
    let file = try skyed.file("binary.txt", Data([0, 1, 2, 3]))
    let seen = try skyed.open([file], [.see(.alert), .click("OK"), .see(.noWindow)])
    #expect(seen[0].alert?.contains("binary.txt") == true)
    #expect(seen[0].alert?.contains("This is a binary file.") == true)
  }

  @Test func otherEncodingsAreReadOnly() throws {
    let bytes = Data("caf\u{E9} cr\u{E8}me".unicodeScalars.map { UInt8($0.value) })
    let file = try skyed.file("latin.txt", bytes)
    let seen = try skyed.open(
      [file],
      [
        .see(.alert), .click("OK"), .see(.window), .type("a"), .press("cmd+s"),
        .press("cmd+shift+s"), .see(.window),
      ])
    #expect(seen[0].alert?.contains("read-only") == true)
    #expect(seen[2].subtitle == "Read-only")
    #expect(seen[2].text == "café crème")
    #expect(try Data(contentsOf: file) == bytes)
  }
}
