import Driver
import Foundation
import Testing

/// Text that takes more than one key. The driver calls the same methods as the input methods of
/// macOS do. It doesn't switch to a real one, because that would change the keyboard of whoever runs
/// the tests.
@Suite final class InputTests {
  private let skyed: Skyed
  init() throws { skyed = try Skyed() }
  deinit { skyed.delete() }

  /// What each input method does, and what that types.
  static let inputs: [(name: String, steps: [Step], text: String)] = [
    ("holding down e", [.type("e"), .insert("é", replacing: 1)], "é"),
    ("Option-E and e", [.compose("´"), .insert("é", replacing: 0)], "é"),
    ("the emoji picker", [.insert("👩‍👩‍👧", replacing: 0)], "👩‍👩‍👧"),
    (
      "Japanese",
      [.compose("n"), .compose("に"), .compose("にほん"), .compose("日本"), .insert("日本", replacing: 0)],
      "日本"
    ),
    ("Pinyin", [.compose("ni"), .compose("ni hao"), .insert("你好", replacing: 0)], "你好"),
    (
      "Korean",
      [
        .compose("ㅎ"), .compose("하"), .compose("한"), .insert("한", replacing: 0), .compose("ㄱ"),
        .insert("글", replacing: 0),
      ], "한글"
    ),
    // One of the ways for Vietnamese.
    ("Telex", [.type("a"), .insert("â", replacing: 1), .insert("ấ", replacing: 1)], "ấ"),
  ]

  @Test(arguments: inputs.indices)
  func typesAndUndoesWhatInputMethodsInsert(_ index: Int) throws {
    let input = Self.inputs[index]
    // In a comment, so that the colors have to keep up too.
    let (before, after) = ("let a = 1;\r\n// é 👋🏽 ", " end\r\n")
    let file = try skyed.file("main.rs", Data((before + after).utf8))
    let seen = try skyed.open(
      [file],
      [.see(.window), .clickText(before.utf16.count)] + input.steps + [
        .see(.window), .seeColor(of: "// é 👋🏽 \(input.text) end", "secondary"), .press("cmd+s"),
        .see(.window),
      ] + Array(repeating: .press("cmd+z"), count: 8) + [.see(.window)])
    let expected = before + input.text + after
    #expect(Array(seen[1].text.utf16) == Array(expected.utf16), "\(input.name)")
    #expect(seen[1].isEdited)
    #expect(seen[1].cursor == (before + input.text).utf16.count)
    #expect(seen[1].cursorIsVisible)
    #expect(!seen[2].isEdited)
    #expect(try Data(contentsOf: file) == Data(expected.utf8))
    #expect(Array(seen[3].text.utf16) == Array((before + after).utf16), "Undo restores the text")
  }

  @Test(arguments: inputs.indices)
  func theFindBarTakesThemToo(_ index: Int) throws {
    let input = Self.inputs[index]
    let file = try skyed.file("notes.txt", Data("one \(input.text) two".utf8))
    let seen = try skyed.open(
      [file],
      [.see(.window), .press("cmd+f")] + input.steps + [
        .seeFind("1 of 1"), .press("tab"),
      ] + input.steps + input.steps + [
        .press("return"), .seeFind("1 of 2"), .press("escape"), .see(.window),
      ])
    #expect(seen[1].selection == input.text, "\(input.name)")
    #expect(seen[3].text == "one \(input.text)\(input.text) two")
  }

  /// Nothing is typed until the input method is done, so there is nothing to save. AppKit keeps an
  /// undo for it, but that must not change anything.
  @Test func cancellingLeavesNothingBehind() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let cancel: [Step] = [.compose("に"), .compose("")]
    let seen = try skyed.open(
      [file],
      [.see(.window)] + cancel + [
        .see(.window), .press("cmd+z"), .see(.window), .type("a"),
      ] + cancel + [
        .see(.window), .press("cmd+z"), .press("cmd+z"), .see(.window), .press("cmd+s"),
        .see(.window),
      ])
    #expect(seen.map(\.text) == ["text", "text", "text", "atext", "text", "text"])
    #expect(seen.map(\.isEdited) == [false, false, false, true, false, false])
    #expect(try Data(contentsOf: file) == Data("text".utf8))
  }

  /// The parts of an emoji, or an accent and its letter, belong together.
  @Test func arrowsAndDeleteTakeWholeCharacters() throws {
    let characters = ["👩‍👩‍👧", "🇷🇸", "👋🏽", "e\u{301}", "が", "한"]
    let file = try skyed.file("notes.txt", Data(characters.joined().utf8))
    let steps = characters.flatMap { _ in [.press("right"), .see(.window)] as [Step] }
    let seen = try skyed.open(
      [file],
      [.see(.window)] + steps + [
        .press("left"), .press("delete"), .press("delete"), .press("delete"), .press("delete"),
        .press("shift+left"), .press("cmd+x"), .see(.window),
      ])
    var ends: [Int] = []
    for character in characters { ends.append((ends.last ?? 0) + character.utf16.count) }
    #expect(seen[1...characters.count].map(\.cursor) == ends)
    #expect(seen.last!.text == "한")
  }

  /// Input methods show their list of words next to the text, where these say it is.
  @Test func inputMethodsKnowWhereTheTextIs() throws {
    let file = try skyed.file("notes.txt", Data("one\ntwo".utf8))
    let seen = try skyed.open(
      [file], [.see(.window), .clickText(4), .compose("日本"), .see(.window)])
    #expect(seen[1].cursor == 6)
    #expect(seen[1].cursorIsAtItsCharacter)
  }
}
