import Driver
import Foundation
import Testing

/// Everything a mouse can do in Skyed, without one.
@Suite final class KeyboardTests {
  private let skyed: Skyed
  init() throws { skyed = try Skyed() }
  deinit { skyed.delete() }

  // MARK: Find bar

  @Test func tabReachesEveryControlInTheFindBar() throws {
    let file = try skyed.file("notes.txt", Data("one ONE".utf8))
    let names = [
      "Replace With", "Match Case", "Regular Expression", "Find Previous", "Find Next", "Done",
      "Replace", "Replace All", "Find",
    ]
    let seen = try skyed.open(
      [file],
      [
        .navigateWithKeyboard, .see(.window), .press("cmd+f"), .type("one"), .seeFind("1 of 2"),
      ]
        + names.flatMap { [.press("tab"), .seeFocus($0)] as [Step] }
        + names.dropLast().reversed().flatMap { [.press("backtab"), .seeFocus($0)] as [Step] } + [
          .press("tab"), .seeFocus("Match Case"), .press("space"), .seeFind("1 of 1"),
          .press("escape"), .seeFocus("Text"), .see(.window),
        ])
    #expect(seen.last?.findStatus == nil, "Escape closes the bar from a button too")
  }

  @Test func theFindBarHasShortcuts() throws {
    let file = try skyed.file("notes.txt", Data("one ONE o.e".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+f"), .type("o.e"), .seeFind("1 of 1"), .press("cmd+alt+r"),
        .seeFind("3 of 3"), .press("cmd+alt+c"), .seeFind("2 of 2"), .press("tab"),
        .seeFocus("Replace With"), .type("1"), .press("cmd+return"), .seeFind("Replaced 2"),
        .press("tab"), .seeFocus("Find"), .press("cmd+alt+r"), .press("cmd+alt+c"),
        .seeFind("Not found"), .press("escape"),
        // Without the bar, they do nothing.
        .press("cmd+return"), .press("cmd+alt+c"), .see(.window),
      ])
    #expect(seen[4].text == "1 ONE 1")
    #expect(seen.last?.text == "1 ONE 1")
  }

  @Test func shortcutsDoNotReplaceInAReadOnlyFile() throws {
    let file = try skyed.file("latin.txt", Data([0x61, 0x0A, 0xE9, 0x61]))
    let seen = try skyed.open(
      [file],
      [
        .see(.alert), .click("OK"), .press("cmd+f"), .type("a"), .seeFind("1 of 2"),
        .press("cmd+return"), .press("cmd+g"), .seeFind("2 of 2"),
      ])
    #expect(!seen[2].isEdited)
    #expect(seen[2].text == seen[1].text)
  }

  /// The text is often replaced off screen. Nobody may do that by accident.
  @Test func replaceAllNeedsTheFocusInTheBarAndIgnoresAHeldKey() throws {
    let file = try skyed.file("notes.txt", Data("a b a".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+f"), .type("a"), .seeFind("1 of 2"), .press("tab"),
        .type("aa"), .clickText(0), .press("cmd+return"), .type("c"), .see(.window),
        .press("cmd+f"), .press("cmd+return"), .seeFind("Replaced 2"),
        .press("hold+cmd+return"), .press("cmd+g"), .seeFind("1 of 4"),
      ])
    #expect(seen[2].text == "ca b a")
    #expect(seen[4].text == "caa b aa")
  }

  // MARK: Text

  @Test func textInAReadOnlyFileCanBeSelected() throws {
    let file = try skyed.file("latin.txt", Data("one\ntwo\n".utf8) + [0xE9])
    let seen = try skyed.open(
      [file],
      [
        .see(.alert), .click("OK"), .press("cmd+l"), .press("cmd+a"), .type("2"), .click("Go"),
        .press("shift+right"), .see(.window), .press("shift+down"), .see(.window),
      ])
    #expect(seen[1].selection == "t")
    #expect(seen[2].selection.hasPrefix("two\n"))
  }

  // MARK: Alerts

  @Test func everyButtonInAnAlertHasAKey() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+l"), .see(.alert), .press("escape"), .see(.window), .type("a"),
        .press("cmd+w"), .see(.alert), .press("escape"), .see(.window),
        .write("other", path: file.path), .press("cmd+s"), .see(.alert),
        // Someone who presses it twice may not have read the question.
        .press("cmd+s"), .see(.alert), .press("cmd+alt+s"), .see(.window),
      ])
    #expect(seen.map(\.buttonsWithoutKey) == Array(repeating: [], count: seen.count))
    #expect(seen[5].alert?.contains("Another app changed") == true)
    #expect(seen[6].alert == seen[5].alert)
    #expect(!seen[7].isEdited)
    #expect(try Data(contentsOf: file) == Data("atext".utf8))
  }

  // MARK: Windows

  @Test func windowsCanBeMinimizedAndComeBack() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+m"), .see(.noWindow), .menu("notes.txt"), .see(.window),
        .menu("Zoom"), .see(.window),
      ])
    #expect(seen[2].title == "notes.txt")
    #expect(seen[3].width != seen[2].width)
  }

  @Test func tabsCanMoveToAnotherWindowAndBack() throws {
    let files = try ["1.txt", "2.txt"].map { try skyed.file($0, Data($0.utf8)) }
    let seen = try skyed.open(
      files,
      [
        .seeFile("2.txt"), .menu("Move Tab to New Window"), .see(.window),
        .menu("Merge All Windows"), .see(.window),
      ])
    #expect(seen.map(\.windows) == [1, 2, 1])
    #expect(seen[2].tabs.sorted() == ["1.txt", "2.txt"])
  }

  @Test func mergingLeavesMinimizedWindowsAlone() throws {
    let files = try ["1.txt", "2.txt", "3.txt"].map { try skyed.file($0, Data($0.utf8)) }
    let seen = try skyed.open(
      files,
      [
        .seeFile("3.txt"), .menu("Move Tab to New Window"), .see(.window), .minimize("2.txt"),
        // Nothing is left to merge, so the item is off.
        .seeFile("3.txt"), .tryMenu("Merge All Windows"), .see(.window),
        .menu("2.txt"), .see(.window),
      ])
    #expect(seen[3].tabs == [])
    #expect(seen[4].tabs == ["1.txt", "2.txt"])
  }
}
