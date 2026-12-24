import Driver
import Foundation
import Testing

@Suite final class LineNumbersTests {
  private let skyed: Skyed
  init() throws { skyed = try Skyed() }
  deinit { skyed.delete() }

  /// The first row of every line has the line's number and the others have none, according to a
  /// full recount. Returns how many rows are the rest of a line that wraps.
  @discardableResult
  private func check(_ seen: Seen, _ location: SourceLocation = #_sourceLocation) -> Int {
    let text = Array(seen.text.utf16)
    var numbers = [0: "1"]
    for position in text.indices.map({ $0 + 1 }) {
      let isInsideCRLF = position < text.count && text[position] == 10 && text[position - 1] == 13
      if [10, 13].contains(text[position - 1]), !isInsideCRLF {
        numbers[position] = "\(numbers.count + 1)"
      }
    }
    #expect(!seen.rows.isEmpty, sourceLocation: location)
    for row in seen.rows {
      #expect(row.number == numbers[row.start], "\(row)", sourceLocation: location)
    }
    return seen.rows.count { numbers[$0.start] == nil }
  }

  /// Opens the sheet, replaces the number in it and presses Go.
  private func go(to line: String) -> [Step] {
    [.press("cmd+l"), .see(.alert), .press("cmd+a"), .type(line), .click("Go")]
  }

  // MARK: Wrapped lines

  @Test func numbersStayRightWhenLongLinesWrap() throws {
    let long = String(repeating: " word", count: 60)
    let text = (1...200).map { "\($0)" + ($0 % 3 == 0 ? long : "") + "\n" }.joined()
    let file = try skyed.file("long.txt", Data(text.utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .type(String(repeating: "typed ", count: 30)), .see(.window),
        .press("return"), .see(.window), .resize(width: 400), .see(.window),
        .resize(width: 1200), .see(.window), .press("cmd+z"), .see(.window),
        // Deletes all lines but the last ones, so that there are fewer than fit in the window.
        .press("cmd+a"), .copy("a\n\(long)\nb"), .press("cmd+v"), .see(.window),
        .press("cmd+z"), .see(.window), .press("cmd+a"), .press("right"), .see(.window),
      ])
    let wrapped = seen.map { check($0) }
    #expect(wrapped.allSatisfy { $0 > 0 })
    #expect(wrapped[3] > wrapped[2], "A narrow window wraps more")
    #expect(seen[2].rows.contains { $0.number == "2" })
    #expect(seen.last?.rows.last?.number == "201")
  }

  /// The rows below stay where they are, so nothing but their numbers has to be drawn again.
  @Test func numbersChangeEvenIfNoRowMoves() throws {
    let long = String(repeating: "a", count: 150)
    let short = String(repeating: "b", count: 90)
    let file = try skyed.file("long.txt", Data("\(long)\n\(short)\nc\n".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .copy("one\ntwo\n"), .press("shift+down"), .press("shift+down"),
        .press("cmd+v"), .see(.window), .press("cmd+z"), .see(.window),
        // Replaces the first line break with an accent that isn't finished.
        .press("right"), .press("left"), .press("shift+right"), .compose("´"), .see(.window),
      ])
    for each in seen { check(each) }
    #expect(
      seen.map { $0.rows.map(\.number) } == [
        ["1", nil, "2", "3", "4"], ["1", "2", "3", "4", "5"], ["1", nil, "2", "3", "4"],
        ["1", nil, nil, "2", "3"],
      ])
  }

  @Test func emptyLinesAndEveryLineBreakCount() throws {
    let texts = ["", "\n", "a", "a\r\n\r\nb\rc\n\n👩‍👩‍👧 e\u{301} 日本\u{2028}d\r", "\r\r\n\n\r"]
    let files = try texts.enumerated().map { try skyed.file("\($0).txt", Data($1.utf8)) }
    let steps = files.map { [Step.seeFile($0.lastPathComponent), .press("cmd+w")] }
    for each in try skyed.open(files, steps.reversed().flatMap(\.self)) { check(each) }
  }

  @Test func thereIsRoomForMoreDigits() throws {
    let text = String(repeating: "\n", count: 9_998)
    let file = try skyed.file("long.txt", Data(text.utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+a"), .press("right"), .see(.window), .press("return"),
        .see(.window), .press("cmd+z"), .see(.window),
      ])
    for each in seen { check(each) }
    #expect(seen.map { $0.rows.last?.number }.dropFirst() == ["9999", "10000", "9999"])
    #expect(!seen[3].isEdited)
  }

  /// Only the last row is drawn again, and it has no text.
  @Test func anEmptyLastLineKeepsItsNumber() throws {
    let file = try skyed.file("a.txt", Data("a\nb\n".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+a"), .press("right"), .type("x"), .see(.window),
        .press("delete"), .see(.window),
      ])
    for each in seen { check(each) }
    #expect(seen[2].rows.map(\.number) == ["1", "2", "3"])
  }

  @Test func numbersStayRightWhileScrolling() throws {
    let long = String(repeating: " word", count: 60)
    let text = (1...300).map { "\($0)" + ($0 % 3 == 0 ? long : "") + "\n" }.joined()
    let file = try skyed.file("long.txt", Data(text.utf8))
    // Less than a row, a few rows, more than the window, the end, and back.
    let distances = [5, 7, 16, 50, 300, 900, 100_000, 100_000, -3, -16, -40, -900, -100_000.0]
    let seen = try skyed.open(
      [file], [.see(.window)] + distances.flatMap { [.scroll($0), .see(.window)] })
    for each in seen { check(each) }
    #expect(seen[8].rows.last?.number == "301")
    #expect(seen[13].rows.first?.number == "1")
    #expect(Set(seen.map { $0.rows.first?.start }).count > 8, "It really scrolled")
  }

  /// The numbers take more room, so the text gets narrower and lines above can wrap again.
  @Test func theCursorStaysVisibleWhenTheNumbersNeedMoreRoom() throws {
    // Fills a row to the last character that fits with three digits, or almost.
    let lines = (1...999).map { String(repeating: "a", count: 95 + $0 % 20) }
    let file = try skyed.file("long.txt", Data(lines.joined(separator: "\n").utf8))
    let seen = try skyed.open(
      [file],
      [.see(.window)] + go(to: "900") + [
        .see(.window), .press("return"), .see(.window), .press("cmd+z"), .see(.window),
      ])
    for each in [seen[0]] + seen[2...] {
      check(each)
      #expect(each.cursorIsVisible)
    }
  }

  // MARK: 8 million lines

  @Test func numbersAreRightIn8MillionLines() throws {
    let count = 8_000_000
    // Some lines have their number as text. The others are empty, because this build isn't
    // optimized and would take long to load them.
    func hasText(_ line: Int) -> Bool { (line + 100) % 1_000_000 < 200 }
    var text = ""
    for line in 1...count { text += hasText(line) ? "\(line)\n" : "\n" }
    let file = try skyed.file("8-million.txt", Data(text.dropLast().utf8))
    let seen = try skyed.open(
      [file],
      [.see(.window)] + go(to: "5000000") + [.see(.window)] + go(to: "8000000") + [.see(.window)]
        + go(to: "1") + [.press("return"), .see(.window)] + go(to: "4000001") + [.see(.window)])
    let windows = seen.filter { $0.alert == nil }
    try #require(windows.count == 5)
    for (index, added) in [0, 0, 0, 1, 1].enumerated() {
      let rows = windows[index].rows
      #expect(rows.count > 20)
      for row in rows where row.start != 0 || added == 0 {
        #expect(row.number == Int(row.text).map { "\($0 + added)" }, "\(row)")
      }
    }
    #expect(windows[1].rows.contains { $0.number == "5000000" })
    #expect(windows[2].rows.last?.number == "8000000")
    #expect(windows[4].rows.contains { $0.number == "4000001" && $0.text == "4000000" })
    #expect(windows.allSatisfy { $0.cursorIsVisible })
  }

  // MARK: Go to line

  @Test func goesToALine() throws {
    let lines = (1...3000).map { "line \($0)\n" }
    let file = try skyed.file("long.txt", Data(lines.joined().utf8))
    let seen = try skyed.open(
      [file],
      [.see(.window)] + go(to: "2345") + [.see(.window), .type("x"), .see(.window)]
        + go(to: "99999999999") + [.see(.window)] + go(to: "0") + [
          .see(.window), .press("cmd+l"), .press("cmd+a"), .type("7"), .click("Cancel"),
          .see(.window),
        ])
    let start = lines.prefix(2344).joined().utf16.count
    #expect(seen[1].alert?.contains("3001") == true, "Says how many lines there are")
    #expect(seen[2].cursor == start)
    #expect(seen[2].cursorIsVisible)
    #expect(seen[2].rows.contains { $0.number == "2345" && $0.text == "line 2345" })
    #expect(!seen[2].isEdited)
    #expect(seen[3].text.contains("\nxline 2345\n"), "The text has the focus again")
    #expect(seen[4].alert?.contains("2345") == true, "Starts with the line of the cursor")
    #expect(seen[5].cursor == seen[5].text.utf16.count, "A line past the end is the last one")
    #expect(seen[7].cursor == 0)
    #expect(seen[8].cursor == 0, "Cancel keeps the cursor")
  }

  @Test func onlyGoesToNumbers() throws {
    let file = try skyed.file("a.txt", Data("a\nb".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+l"), .see(.alert), .press("cmd+a"), .type("b"), .see(.alert),
        .press("delete"), .see(.alert), .type(" 2 "), .see(.alert), .click("Go"), .see(.window),
      ])
    #expect(seen[1...4].map(\.defaultButtonIsEnabled) == [true, false, false, true])
    #expect(seen[1].defaultButton == "Go")
    #expect(seen[5].cursor == 2)
  }

  @Test func goesToALineInAReadOnlyFile() throws {
    let file = try skyed.file("latin.txt", Data([0x61, 0x0A, 0xE9]))
    let seen = try skyed.open(
      [file], [.see(.alert), .click("OK")] + go(to: "2") + [.see(.window)])
    #expect(seen[2].cursor == 2)
    check(seen[2])
  }
}
