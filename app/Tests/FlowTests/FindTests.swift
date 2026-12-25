import Driver
import Foundation
import Testing

@Suite final class FindTests {
  private let skyed: Skyed
  init() throws { skyed = try Skyed() }
  deinit { skyed.delete() }

  /// Opens the bar and types into both fields.
  private func fill(_ query: String, _ replacement: String) -> [Step] {
    [
      .press("cmd+f"), .press("cmd+a"), .type(query), .press("tab"), .press("cmd+a"),
      .type(replacement),
    ]
  }

  // MARK: Flow 8

  @Test(arguments: [
    (false, "É", "[$1\\n]", 3, "[$1\\n] one\r\n👩‍👩‍👧 [$1\\n]\ttwo\r[$1\\n]nd"),
    (true, "(\\w+)(\\s)(?=one)", "$2$1", 1, " éone\r\n👩‍👩‍👧 e\u{301}\ttwo\rÉnd"),
    (true, "^", "> ", 3, "> é one\r\n> 👩‍👩‍👧 e\u{301}\ttwo\r> Énd"),
  ])
  func flow8UndoRestoresReplaceAll(
    _ isRegex: Bool, _ query: String, _ replacement: String, _ count: Int, _ expected: String
  ) throws {
    let text = "é one\r\n👩‍👩‍👧 e\u{301}\ttwo\rÉnd"
    let file = try skyed.file("notes.txt", Data(text.utf8))
    let seen = try skyed.open(
      [file],
      [.see(.window), .press("cmd+f")] + (isRegex ? [.push("Regular Expression")] : [])
        + fill(query, replacement) + [
          .push("Replace All"), .seeFind("Replaced \(count)"), .press("cmd+z"), .see(.window),
          .press("cmd+shift+z"), .see(.window), .press("escape"), .press("cmd+z"), .see(.window),
        ])
    func units(_ text: String) -> [UInt16] { Array(text.utf16) }
    #expect(units(seen[1].text) == units(expected))
    #expect(seen[1].isEdited)
    #expect(units(seen[2].text) == units(text), "One undo in the bar restores everything")
    #expect(!seen[2].isEdited)
    #expect(!seen[2].canUndo)
    #expect(units(seen[3].text) == units(expected))
    #expect(units(seen[4].text) == units(text), "One undo in the text does too")
  }

  @Test func undoOfReplaceAllKeepsWhatWasTypedBefore() throws {
    let file = try skyed.file("notes.txt", Data("a b a".utf8))
    let seen = try skyed.open(
      [file],
      [.see(.window), .type("a ")] + fill("a", "c") + [
        .push("Replace All"), .seeFind("Replaced 3"), .press("escape"), .type("d"), .see(.window),
        .press("cmd+z"), .see(.window), .press("cmd+z"), .see(.window), .press("cmd+z"),
        .see(.window),
      ])
    #expect(seen[1...].map(\.text) == ["c c b c", "c c b cd", "c c b c", "a a b a", "a b a"])
    #expect(!seen[5].isEdited)
  }

  // MARK: Finding

  @Test func findsWhileTypingAndGoesAround() throws {
    let lines = (1...3000).map { "line \($0)\n" }
    let file = try skyed.file("long.txt", Data(lines.joined().utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+f"), .see(.window), .type("LINE 29"), .seeFind("1 of 111"),
        .type("9"), .seeFind("1 of 11"), .press("return"), .seeFind("2 of 11"),
        .press("cmd+g"), .seeFind("3 of 11"), .press("cmd+shift+g"), .press("cmd+shift+g"),
        .press("cmd+shift+g"), .seeFind("11 of 11"), .push("Find Next"), .seeFind("1 of 11"),
        .push("Find Previous"), .seeFind("11 of 11"), .press("escape"), .see(.window),
        .press("right"), .type("x"), .see(.window),
      ])
    #expect(seen[0].findStatus == nil)
    #expect(seen[1].findStatus == "")
    let text = seen[0].text as NSString
    for (each, line) in zip(seen[2...8], [29, 299, 2990, 2991, 2999, 299, 2999]) {
      #expect(each.cursor == text.range(of: "line \(line)\n").location)
      #expect(each.selection == (line == 29 ? "line 29" : "line 299"))
      #expect(each.cursorIsVisible)
      #expect(!each.isEdited)
    }
    #expect(seen[9].findStatus == nil, "Escape closes the bar")
    #expect(seen[10].text.contains("\nline 299x9\n"), "The text has the focus again")
  }

  @Test func theBarHidesNoText() throws {
    let lines = (1...300).map { "line \($0)\n" }
    let file = try skyed.file("long.txt", Data(lines.joined().utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+f"), .see(.window), .type("line 200"), .seeFind("1 of 1"),
        .press("cmd+a"), .type("line 1\\b"), .push("Regular Expression"), .seeFind("1 of 1"),
        .press("escape"), .see(.window), .press("cmd+l"), .press("cmd+a"), .type("250"),
        .click("Go"), .press("cmd+f"), .see(.window), .press("escape"), .press("cmd+l"),
        .press("cmd+a"), .type("1"), .click("Go"), .see(.window), .scroll(400), .see(.window),
        .press("cmd+f"), .press("escape"), .see(.window),
      ])
    #expect(seen.map(\.cursorIsVisible) == Array(repeating: true, count: 7) + [false, false])
    #expect(seen[7].rows == seen[8].rows, "Closing the bar moves the text back")
    #expect(seen[4].rows.first?.number == "1", "No gap stays where the bar was")
    #expect(seen[6].rows.first?.number == "1")
  }

  @Test func matchesCaseAndRegularExpressions() throws {
    let file = try skyed.file("a.txt", Data("Ab ab a.\nAB".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+f"), .type("ab"), .seeFind("1 of 3"), .push("Match Case"),
        .seeFind("1 of 1"), .press("cmd+a"), .type("a."), .seeFind("1 of 1"),
        .push("Regular Expression"), .seeFind("2 of 2"), .push("Match Case"),
        .seeFind("3 of 4"), .type("("), .seeFind("Parentheses don't match, at character 3."),
        .press("delete"),
        .type("zz"), .seeFind("Not found"), .press("cmd+a"), .press("delete"), .seeFind(""),
      ])
    #expect(seen[1...5].map(\.selection) == ["Ab", "ab", "a.", "a.", "a."])
    #expect(seen.last?.text == "Ab ab a.\nAB")
  }

  /// Such as the letter of an é, or one half of a line break.
  @Test func findsAndReplacesInsideCharacters() throws {
    let file = try skyed.file("a.txt", Data("e\u{301} e\u{301}\r\ne\r\n".utf8))
    let seen = try skyed.open(
      [file],
      [.see(.window), .press("cmd+f"), .push("Regular Expression")] + fill("e|\\n", "a") + [
        .seeFind("1 of 5"), .press("cmd+g"), .seeFind("2 of 5"), .press("cmd+g"),
        .seeFind("3 of 5"), .press("cmd+g"), .seeFind("4 of 5"), .press("cmd+shift+g"),
        .seeFind("3 of 5"), .press("cmd+shift+g"), .seeFind("2 of 5"), .push("Replace"),
        .seeFind("2 of 4"), .push("Replace"), .seeFind("2 of 3"),
      ])
    #expect(
      Array(seen.last!.text.utf16) == Array("e\u{301} a\u{301}\rae\r\n".utf16))
  }

  @Test func usesExactlyWhatIsTyped() throws {
    let typed = "\"a\" -- 'b'... teh  (c) 1/2"
    let file = try skyed.file("a.txt", Data("x \(typed)".utf8))
    let seen = try skyed.open(
      [file],
      [.see(.window)] + fill(typed, "") + [.seeFind("1 of 1")] + fill("x", typed + " ") + [
        .push("Replace All"), .seeFind("Replaced 1"),
      ])
    #expect(seen[2].text == "\(typed)  \(typed)")
  }

  /// What was found before an edit is no longer where it was.
  @Test func searchesAgainAfterAnEdit() throws {
    let file = try skyed.file("a.txt", Data("one two one".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+f"), .type("one"), .seeFind("1 of 2"), .press("escape"),
        .press("left"), .type("a one "), .press("cmd+g"), .seeFind("2 of 3"), .press("cmd+g"),
        .seeFind("3 of 3"), .press("cmd+z"), .seeFind(""), .press("cmd+g"), .see(.window),
      ])
    #expect(seen[2].cursor == 6)
    #expect(seen[3].cursor == 14)
    #expect(seen[3].selection == "one")
    #expect(seen[4].text == "one two one")
  }

  // MARK: Replacing one

  @Test func replacesOneAfterTheOther() throws {
    let file = try skyed.file("a.txt", Data("cat, dog, cat, cat".utf8))
    let seen = try skyed.open(
      [file],
      [.see(.window)] + fill("cat", "a cat") + [
        .seeFind("1 of 3"), .push("Replace"), .seeFind("2 of 3"), .press("cmd+g"),
        .seeFind("3 of 3"), .press("return"), .seeFind("1 of 3"), .press("cmd+z"),
        .see(.window), .press("cmd+z"), .see(.window),
      ])
    #expect(seen[2].text == "a cat, dog, cat, cat")
    #expect(seen[2].cursor == 12, "Goes to the next one, and not into the new text")
    #expect(seen[4].text == "a cat, dog, cat, a cat")
    #expect(seen[5].text == "a cat, dog, cat, cat", "Each has its own undo")
    #expect(seen[6].text == "cat, dog, cat, cat")
    #expect(!seen[6].isEdited)
  }

  @Test func replacesWithGroupsAndAtEmptyMatches() throws {
    let file = try skyed.file("a.txt", Data("a=1\nb=2".utf8))
    let seen = try skyed.open(
      [file],
      [.see(.window), .press("cmd+f"), .push("Regular Expression")]
        + fill("(\\w)=(\\d)", "$2=$1") + [
          .seeFind("1 of 2"), .push("Replace"), .seeFind("1 of 1"), .press("cmd+a"),
          .type("$3"), .push("Replace"), .seeFind("There is no group 3. The last one is $2."),
        ] + fill("$", ";") + [
          .seeFind("2 of 2"), .press("cmd+g"), .seeFind("1 of 2"), .push("Replace"),
          .seeFind("2 of 2"), .push("Replace"), .seeFind("1 of 2"),
        ])
    #expect(seen[2].text == "1=a\nb=2")
    #expect(seen[6].text == "1=a;\nb=2")
    #expect(seen[7].text == "1=a;\nb=2;")
  }

  @Test func onlyFindsInAReadOnlyFile() throws {
    let file = try skyed.file("latin.txt", Data([0x61, 0x0A, 0xE9, 0x61]))
    let seen = try skyed.open(
      [file],
      [.see(.alert), .click("OK")] + fill("a", "b") + [
        .press("return"), .press("cmd+g"), .seeFind("2 of 2"),
      ])
    #expect(seen[1].disabledButtons == ["Replace", "Replace All"])
    #expect(seen[1].text == seen[0].text)
    #expect(!seen[1].isEdited)
  }

  // MARK: Slow searches

  @Test func searching100MBDoesNotFreezeTheWindow() throws {
    let folder = URL(filePath: #filePath).appending(path: "../../../../testdata").standardized
    let text = try Data(contentsOf: folder.appending(path: "json-100mb.json"))
    let file = try skyed.file("big.json", text + Data("\nThe END é".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+f"), .watchSearch(typing: "the end É"), .press("cmd+a"),
        .watchSearch(typing: "\"id"), .press("escape"), .see(.window),
      ])
    #expect(seen[1].findStatus == "1 of 1")
    #expect(seen[1].selection == "The END é")
    #expect(seen[1].cursorIsVisible)
    #expect(seen[2].findStatus?.hasPrefix("1 of ") == true)
    for each in seen[1...2] {
      #expect(each.searchMilliseconds.count > 20, "It could respond while it was searching")
      // This build isn't optimized and other tests run at the same time. But a window that waits for
      // the search would be stuck for several seconds.
      #expect(each.searchMilliseconds.max()! < 1500)
    }
  }

  /// This pattern would take years.
  private static let slow = "(x+x+)+y"

  @Test func aSlowSearchCanBeCancelled() throws {
    let text = String(repeating: "x", count: 60) + " end"
    let file = try skyed.file("a.txt", Data(text.utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+f"), .push("Regular Expression"), .type(Self.slow),
        .seeFind("Searching…"), .press("cmd+a"), .type("end"), .seeFind("1 of 1"),
        .press("cmd+a"), .type(Self.slow), .seeFind("Searching…"), .press("escape"),
        .press("cmd+a"), .type("a"), .see(.window),
      ])
    #expect(seen[2].selection == "end")
    #expect(seen[4].text == "a")
  }

  /// This takes about four seconds to search, and then finds every b.
  private static let quiteSlow = (
    query: "(x+x+)+y|b", text: String(repeating: "x", count: 26) + "\nb\nb\nb\n"
  )

  /// The replacement was worked out for the text before the edit.
  @Test func anEditStopsReplaceAll() throws {
    let file = try skyed.file("a.txt", Data(Self.quiteSlow.text.utf8))
    let seen = try skyed.open(
      [file],
      [.see(.window), .type("c"), .press("cmd+f"), .push("Regular Expression")]
        + fill(Self.quiteSlow.query, "d") + [
          .push("Replace All"), .seeFind("Searching…"), .press("cmd+z"), .seeFind("Stopped"),
          // As slow, so the first one would be done by now.
          .press("cmd+g"), .seeFind("1 of 3"),
        ])
    #expect(seen.last?.text == Self.quiteSlow.text)
    #expect(seen.last?.isEdited == false)
  }

  /// Otherwise the next key would replace the match.
  @Test func aSearchDoesNotMoveACursorThatWasMoved() throws {
    let file = try skyed.file("a.txt", Data(Self.quiteSlow.text.utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+f"), .push("Regular Expression"),
        .type(Self.quiteSlow.query), .seeFind("Searching…"), .clickText(28),
        .seeFind("3 found"), .press("cmd+g"), .seeFind("2 of 3"),
      ])
    #expect(seen[2].cursor == 28)
    #expect(seen[2].selection == "")
    #expect(seen[3].cursor == 29)
  }

  /// The one that Replace works out is for the match that was selected.
  @Test func movingTheCursorStopsReplace() throws {
    let file = try skyed.file("a.txt", Data(Self.quiteSlow.text.utf8))
    let seen = try skyed.open(
      [file],
      [.see(.window), .press("cmd+f"), .push("Regular Expression")]
        + fill(Self.quiteSlow.query, "d") + [
          .seeFind("1 of 3"), .clickText(0), .push("Replace"), .seeFind("Searching…"),
          .clickText(28), .seeFind("Stopped"),
        ])
    #expect(seen.last?.text == Self.quiteSlow.text)
    #expect(seen.last?.cursor == 28)
  }

  @Test func closingTheBarForgetsTheSearch() throws {
    let file = try skyed.file("a.txt", Data(Self.quiteSlow.text.utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+f"), .push("Regular Expression"),
        .type(Self.quiteSlow.query), .seeFind("Searching…"), .press("escape"),
        .press("cmd+f"), .see(.window), .press("return"), .seeFind("1 of 3"),
      ])
    #expect(seen[2].findStatus == "")
  }
}
