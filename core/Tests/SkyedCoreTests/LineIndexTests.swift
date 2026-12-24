import SkyedCore
import XCTest

/// Where every line starts, counted from scratch.
private func recount(_ text: NSString) -> [Int] {
  var units = [unichar](repeating: 0, count: text.length)
  text.getCharacters(&units, range: NSRange(location: 0, length: text.length))
  var starts = [0]
  var position = 0
  while position < units.count {
    let isPair = units[position...].starts(with: [0x0D, 0x0A])
    let isBreak = units[position] == 0x0A || units[position] == 0x0D
    position += isPair ? 2 : 1
    if isBreak { starts.append(position) }
  }
  return starts
}

/// Checks the start of every line, and the line of every position.
private func assertMatchesRecount(
  _ index: LineIndex, _ text: NSString, _ message: String = "", line: UInt = #line
) {
  let starts = recount(text)
  guard index.lineCount == starts.count else {
    return XCTFail("\(index.lineCount) lines, not \(starts.count) \(message)", line: line)
  }
  for (number, start) in zip(1..., starts) {
    let end = number < starts.count ? starts[number] : text.length + 1
    guard index.start(ofLine: number) == start,
      (start..<end).allSatisfy({ index.line(at: $0) == number })
    else { return XCTFail("line \(number) is wrong \(message)", line: line) }
  }
}

final class LineIndexTests: XCTestCase {
  private func edit(
    _ index: inout LineIndex, _ text: NSMutableString, _ range: NSRange, with new: String
  ) {
    text.replaceCharacters(in: range, with: new)
    let length = new.utf16.count
    index.update(
      edited: range.location..<range.location + length, changeInLength: length - range.length,
      in: text)
  }

  func testEveryLineEnding() {
    let texts: [(String, [Int])] = [
      ("", [0]), ("a", [0]), ("\n", [0, 1]), ("\r", [0, 1]), ("\r\n", [0, 2]),
      ("a\nb\rc\r\nd", [0, 2, 4, 7]), ("\n\r", [0, 1, 2]), ("\r\r\n\n", [0, 1, 3, 4]),
      // One emoji is two positions, and so is e + accent.
      ("😀\ne\u{301}\n", [0, 3, 6]),
      // Compilers don't count these as line breaks, so `file.rs:42` would open the wrong line.
      ("a\u{2028}b\u{2029}c\u{85}d\u{B}e\u{C}f", [0]),
    ]
    for (text, starts) in texts {
      let index = LineIndex(text as NSString)
      let name = text.debugDescription
      XCTAssertEqual((1...index.lineCount).map { index.start(ofLine: $0) }, starts, name)
      assertMatchesRecount(index, text as NSString, name)
    }
  }

  func testLinesAndPositionsOutsideTheText() {
    let index = LineIndex("a\nb\n")
    XCTAssertNil(index.start(ofLine: -1))
    XCTAssertNil(index.start(ofLine: 0))
    XCTAssertEqual(index.start(ofLine: 3), 4)
    XCTAssertNil(index.start(ofLine: 4))
    XCTAssertEqual(index.line(at: 4), 3)
    XCTAssertEqual(index.line(at: 1_000), 3)
  }

  func testEditsThatSplitAndJoinCRLF() {
    let edits: [(String, NSRange, String)] = [
      ("a\r\nb", NSRange(location: 2, length: 0), "x"),
      ("a\rx\nb", NSRange(location: 2, length: 1), ""),
      ("a\r\nb", NSRange(location: 1, length: 1), ""),
      ("a\r\nb", NSRange(location: 2, length: 1), ""),
      ("a\rb", NSRange(location: 2, length: 0), "\n"),
      ("a\nb", NSRange(location: 1, length: 0), "\r"),
      ("\r\n", NSRange(location: 0, length: 1), ""),
      ("a\r\nb", NSRange(location: 0, length: 4), ""),
      ("", NSRange(location: 0, length: 0), "\r\n"),
    ]
    for (before, range, new) in edits {
      let text = NSMutableString(string: before)
      var index = LineIndex(text)
      edit(&index, text, range, with: new)
      assertMatchesRecount(index, text, "\(before.debugDescription) \(range) \(new)")
    }
  }

  /// A short text, so that most edits touch a line break, checked after every edit.
  func testTenThousandRandomEditsMatchARecount() {
    let pieces = ["\n", "\r", "\r\n", "\n\r", "a", "é", "😀", "\u{2028}", "some words"]
    var random = Random(state: 1)
    let text = NSMutableString()
    var index = LineIndex(text)
    for number in 1...10_000 {
      let start = Int.random(in: 0...text.length, using: &random)
      // Removes more than it adds once the text is long.
      let most = min(text.length - start, text.length > 200 ? 40 : 6)
      let range = NSRange(location: start, length: Int.random(in: 0...most, using: &random))
      let new = (0..<Int.random(in: 0...4, using: &random))
        .map { _ in pieces.randomElement(using: &random)! }.joined()
      edit(&index, text, range, with: new)
      assertMatchesRecount(index, text, "after edit \(number)")
      if testRun!.failureCount > 0 { return }
    }
  }

  /// Long texts are read in parts of 65,536 units. A line break can be where two parts meet.
  func testLineBreaksWherePartsMeet() {
    for length in 65_533...65_538 {
      for ending in ["\n", "\r", "\r\n", "\n\r"] {
        let new = String(repeating: "x", count: length) + ending + "y"
        let start = length + ending.utf16.count
        var pasted = LineIndex("")
        pasted.update(edited: 0..<start + 1, changeInLength: start + 1, in: new as NSString)
        for index in [LineIndex(new as NSString), pasted] {
          let name = "\(length) \(ending.debugDescription)"
          XCTAssertEqual(index.lineCount, ending == "\n\r" ? 3 : 2, name)
          XCTAssertEqual(index.start(ofLine: index.lineCount), start, name)
        }
      }
    }
  }

  /// Long enough to be read in several parts, before and after the edits.
  func testTenThousandRandomEditsInALongText() {
    var random = Random(state: 2)
    let text = NSMutableString(string: String(repeating: "word\r\n\n12345\r", count: 6_000))
    XCTAssertGreaterThan(text.length, 1 << 16)
    var index = LineIndex(text)
    assertMatchesRecount(index, text, "after loading")
    for _ in 1...10_000 {
      let start = Int.random(in: 0...text.length, using: &random)
      let range = NSRange(
        location: start, length: min(text.length - start, Int.random(in: 0...4, using: &random)))
      let new = ["", "\n", "\r", "\r\n", "x", "two\nlines"].randomElement(using: &random)!
      edit(&index, text, range, with: new)
    }
    XCTAssertGreaterThan(text.length, 1 << 16)
    assertMatchesRecount(index, text, "after all edits")
    edit(&index, text, NSRange(location: 5, length: text.length - 10), with: text as String)
    assertMatchesRecount(index, text, "after a long paste")
    edit(&index, text, NSRange(location: 0, length: text.length), with: "")
    assertMatchesRecount(index, text, "after deleting everything")
  }
}
