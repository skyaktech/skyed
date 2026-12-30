import Driver
import Foundation
import Testing

/// What VoiceOver gets from Skyed. Whether that sounds right needs a person.
@Suite final class AccessibilityTests {
  private let skyed: Skyed
  init() throws { skyed = try Skyed() }
  deinit { skyed.delete() }

  /// Every control, with its name and value. Fails if one has no name.
  private func controls(_ seen: Seen) -> [String] {
    let roles = ["AXTextArea", "AXTextField", "AXCheckBox", "AXButton", "AXRadioButton"]
    let controls = seen.elements.filter { roles.contains($0.role) }
    #expect(controls.allSatisfy { !$0.name.isEmpty }, "\(controls)")
    return controls.filter { !$0.name.hasPrefix("AX") }
      .map { $0.value.isEmpty ? $0.name : "\($0.name): \($0.value)" }
  }

  private func texts(_ seen: Seen) -> [String] {
    seen.elements.filter { $0.role == "AXStaticText" }.map(\.value)
  }

  // MARK: Controls

  @Test func voiceOverFindsTheTextAndEveryControl() throws {
    let file = try skyed.file("notes.txt", Data("one two one".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .seeElements, .press("cmd+f"), .type("one"), .push("Match Case"),
        .seeFind("1 of 2"), .seeElements, .press("escape"), .seeElements,
      ])
    #expect(controls(seen[1]) == ["Text"])
    #expect(
      controls(seen[3]) == [
        "Text", "Find: one", "Match Case: 1", "Regular Expression: 0", "Find Previous",
        "Find Next", "Done", "Replace With", "Replace", "Replace All",
      ])
    #expect(texts(seen[3]).contains("1 of 2"))
    #expect(controls(seen[4]) == ["Text"], "The bar is gone for VoiceOver too")
  }

  @Test func voiceOverFindsWhatAlertsSay() throws {
    let file = try skyed.file("notes.txt", Data("one\ntwo".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+l"), .see(.alert), .seeElements, .press("escape"),
        .see(.window), .type("a"), .press("cmd+w"), .see(.alert), .seeElements,
      ])
    #expect(controls(seen[2]).sorted() == ["Cancel", "Go", "Line number: 1"])
    #expect(texts(seen[2]) == ["Go to Line", "Enter a number from 1 to 2."])
    #expect(controls(seen[5]).sorted() == ["Cancel", "Don’t Save", "Save"])
    #expect(texts(seen[5]).first == "Do you want to save the changes to “notes.txt”?")
  }

  @Test func voiceOverFindsTabsAndReadOnly() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let other = try skyed.file("latin.txt", Data([0x61, 0xE9]))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+o"), .choose(path: other.path), .see(.alert), .click("OK"),
        .seeFile("latin.txt"), .seeElements,
      ])
    let names = controls(seen[3])
    #expect(names.contains { $0.hasPrefix("notes.txt") }, "\(names)")
    #expect(names.contains { $0.hasPrefix("latin.txt") }, "\(names)")
    #expect(texts(seen[3]).contains { $0.hasSuffix("Read-only") })
  }

  // MARK: Announcements

  /// The focus stays in the find bar, so VoiceOver wouldn't notice these.
  @Test func voiceOverSaysWhatTheSearchFound() throws {
    // The driver remembers every announcement. Neither "o" nor "on" should say "1 of 2"
    // before the search for "one" has selected its first match.
    let file = try skyed.file("notes.txt", Data("one only one".utf8))
    _ = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+f"), .type("one"), .hear("1 of 2"), .press("return"),
        .hear("2 of 2"), .press("tab"), .type("1"), .push("Replace All"), .hear("Replaced 2"),
        .press("backtab"), .press("cmd+a"), .type("x"), .hear("Not found"),
        .press("cmd+alt+r"), .hear("Regular Expression on"), .type("("),
        .hear("Parentheses don't match, at character 2."),
      ])
  }

  // MARK: Lines

  @Test func voiceOverReadsTheRowWithTheCursor() throws {
    let long = String(repeating: "word ", count: 60)
    let file = try skyed.file("notes.txt", Data("one\r\n\(long)\r\n日本 👩‍👩‍👧".utf8))
    let seen = try skyed.open(
      [file],
      [.see(.window), .hearLine] + (1...4).flatMap { _ in [.press("down"), .hearLine] as [Step] })
    let lines = seen[1...].map(\.spokenLine!)
    #expect(lines[0] == SpokenLine(number: 1, text: "one\r\n"))
    #expect(lines[1...3].map(\.text).joined() == long + "\r\n")
    #expect(lines[4] == SpokenLine(number: 5, text: "日本 👩‍👩‍👧"))
  }

  /// In larger files, these are the lines of the file, with the numbers that are on screen.
  @Test func voiceOverReadsLinesOfALargerFile() throws {
    let long = String(repeating: "word ", count: 100)
    let huge = String(repeating: "👩‍👩‍👧 ", count: 40_000)
    let file = try skyed.file("notes.txt", Data("one\r\n\(long)\r\n\r\n\(huge)\nend\n".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .hearLine, .press("down"), .press("down"), .hearLine, .press("up"),
        .press("up"), .press("cmd+l"), .press("cmd+a"), .type("3"), .click("Go"), .hearLine,
        .press("down"), .press("down"), .hearLine, .press("cmd+down"), .hearLine, .press("up"),
        .hearLine,
      ])
    let lines = seen[1...].map(\.spokenLine!)
    #expect(lines[0] == SpokenLine(number: 1, text: "one\r\n"))
    #expect(lines[1] == SpokenLine(number: 2, text: long + "\r\n"))
    #expect(lines[2] == SpokenLine(number: 3, text: "\r\n"))
    // All of it would take minutes to read.
    #expect(lines[3].number == 4)
    #expect((20...400).contains(lines[3].text.utf16.count))
    #expect(lines[3].text.allSatisfy { $0 == " " || $0 == "👩‍👩‍👧" })
    #expect(lines[4] == SpokenLine(number: 6, text: ""))
    #expect(lines[5] == SpokenLine(number: 5, text: "end\n"))
  }
}
