import SkyedCore
import XCTest

final class SearchTests: XCTestCase {
  /// The text of every match.
  private func found(
    _ query: String, in text: String, isRegex: Bool = false, matchesCase: Bool = false
  ) throws -> [String] {
    let search = try Search(query, isRegex: isRegex, matchesCase: matchesCase)
    return try search.matches(in: text).map { (text as NSString).substring(with: NSRange($0)) }
  }

  private func replaced(
    _ query: String, in text: String, with new: String, isRegex: Bool = false
  ) throws -> String {
    let search = try Search(query, isRegex: isRegex)
    guard let result = try search.replaceAll(in: text, with: new) else { return text }
    XCTAssertEqual(result.count, try search.matches(in: text).count)
    return (text as NSString).replacingCharacters(in: NSRange(result.range), with: result.text)
  }

  /// Compares every unit. `==` on strings treats é and e + accent as the same text.
  private func assertUnits(_ first: String, _ second: String, line: UInt = #line) {
    XCTAssertEqual(Array(first.utf16), Array(second.utf16), "\(first), \(second)", line: line)
  }

  // MARK: Plain text

  func testPlainText() throws {
    let search = try Search("a.b")
    XCTAssertEqual(try search.matches(in: "a.b axb A.B"), [0..<3, 8..<11])
    XCTAssertEqual(try Search("aa").matches(in: "aaaaa"), [0..<2, 2..<4])
    XCTAssertEqual(try Search("no").matches(in: "text"), [])
    XCTAssertEqual(try Search("no").matches(in: ""), [])
    XCTAssertEqual(try found("\n", in: "a\r\nb\nc"), ["\n", "\n"])
  }

  func testMatchCase() throws {
    for isRegex in [false, true] {
      XCTAssertEqual(
        try found("Été", in: "été ÉTÉ Été", isRegex: isRegex), ["été", "ÉTÉ", "Été"])
      XCTAssertEqual(
        try found("Été", in: "été ÉTÉ Été", isRegex: isRegex, matchesCase: true), ["Été"])
    }
  }

  func testAnEmptyQueryFindsNothing() throws {
    for isRegex in [false, true] {
      let search = try Search("", isRegex: isRegex)
      XCTAssertEqual(try search.matches(in: "text"), [])
      XCTAssertNil(try search.replaceAll(in: "text", with: "x"))
    }
  }

  func testAccentsMatchHoweverTheyAreStored() throws {
    let text = "\u{E9} e\u{301} e"
    for query in ["\u{E9}", "e\u{301}"] {
      XCTAssertEqual(try Search(query).matches(in: text), [0..<1, 2..<4])
      assertUnits(try replaced(query, in: text, with: "x"), "x x e")
    }
    // An e with an accent isn't an e.
    XCTAssertEqual(try Search("e").matches(in: text), [5..<6])
    XCTAssertEqual(try Search("\u{301}").matches(in: text), [])
  }

  func testNeverFindsAPartOfAnEmoji() throws {
    for (query, text, expected) in [
      ("👩", "👩‍👩‍👧 👩", [9..<11]),  // A family is three people joined together.
      ("👧", "👩‍👩‍👧 👧", [9..<11]),
      ("👍", "👍🏽 👍", [5..<7]),
      ("🇸🇺", "🇷🇸🇺🇸 🇸🇺", [9..<13]),  // The flags of Serbia and the US contain S and U.
      ("👩👩", "👧‍👩👩👩", [5..<9]),  // The first 👩 belongs to the emoji before it.
      ("👩‍👩‍👧", "👩‍👩‍👧👩‍👩‍👧", [0..<8, 8..<16]),
    ] {
      XCTAssertEqual(try Search(query).matches(in: text), expected, "\(query) in \(text)")
    }
    assertUnits(try replaced("👩", in: "👩‍👩‍👧👩é", with: "e"), "👩‍👩‍👧eé")
  }

  /// Compared with a search that goes one whole character at a time.
  func testRandomTextMatchesASlowSearch() throws {
    let parts = [
      "e", "e", "E", "\u{E9}", "\u{C9}", "\u{301}", "\u{323}", "👩", "👧", "\u{200D}", "\u{1F3FD}",
      "🇷", "🇸", "❤", "\u{FE0F}", " ", "한", "\u{1112}\u{1161}\u{11AB}",
    ]
    var random = Random(state: 1)
    var total = 0
    for _ in 1...20_000 {
      func text(_ count: Int) -> String {
        (0..<count).map { _ in parts.randomElement(using: &random)! }.joined()
      }
      let query = text(Int.random(in: 1...3, using: &random))
      let all = text(Int.random(in: 0...20, using: &random))
      for matchesCase in [true, false] {
        let wanted = Array(matchesCase ? query : query.lowercased())
        let characters = Array(matchesCase ? all : all.lowercased())
        var expected: [Range<Int>] = []
        var index = 0
        var position = 0
        while index < characters.count {
          let candidate = characters[index...].prefix(wanted.count)
          let isMatch = candidate.elementsEqual(wanted)
          let taken = isMatch ? candidate : candidate.prefix(1)
          let length = taken.reduce(0) { $0 + $1.utf16.count }
          if isMatch { expected.append(position..<position + length) }
          position += length
          index += taken.count
        }
        total += expected.count
        XCTAssertEqual(
          try Search(query, matchesCase: matchesCase).matches(in: all), expected,
          "\(query.unicodeScalars.map(\.value)) in \(all.unicodeScalars.map(\.value))")
      }
    }
    XCTAssertGreaterThan(total, 1_000)
  }

  func testEveryOrderOfTwoAccentsMatches() throws {
    // ệ, ẹ + ^, ê + dot, e + dot + ^, e + ^ + dot.
    let forms = [
      "\u{1EC7}", "\u{1EB9}\u{302}", "\u{EA}\u{323}", "e\u{323}\u{302}", "e\u{302}\u{323}",
    ]
    for query in forms {
      for text in forms {
        let length = text.utf16.count
        XCTAssertEqual(
          try Search(query.uppercased()).matches(in: "e" + text + "\u{EA}"), [1..<1 + length])
      }
    }
    let manyAccents = "e" + String(repeating: "\u{301}\u{323}", count: 20)
    XCTAssertEqual(try Search(manyAccents).matches(in: "e" + manyAccents), [1..<42])
  }

  func testAccentsInTheSamePlaceKeepTheirOrder() throws {
    // Above, below and attached can be in any order. Two above each other can't.
    let query = "e\u{327}\u{323}\u{301}"
    XCTAssertEqual(try Search(query).matches(in: "e\u{301}\u{323}\u{327}"), [0..<4])
    XCTAssertEqual(try Search("e\u{301}\u{300}").matches(in: "e\u{300}\u{301}"), [])
  }

  /// Unicode has these characters twice, or never combines them.
  func testCharactersWithTwoCodesMatch() throws {
    for (first, second) in [
      ("\u{C5}", "\u{212B}"), ("Ω", "\u{2126}"), ("\u{915}\u{93C}", "\u{958}"),
      ("\u{8C48}", "\u{F900}"), ("\u{5E9}\u{5C1}", "\u{FB2A}"),
      ("\u{C5}\u{323}", "\u{212B}\u{323}"),
    ] {
      for (query, text) in [(first, second), (second, first), (first, first), (second, second)] {
        XCTAssertEqual(
          try Search(query, matchesCase: true).matches(in: text), [0..<text.utf16.count],
          "\(query.unicodeScalars) in \(text.unicodeScalars)")
      }
    }
  }

  func testOneHugeCharacterIsNotSlow() throws {
    let clock = ContinuousClock()
    for (query, text) in [
      ("e", "e" + String(repeating: "\u{301}", count: 40_000)),
      ("👩", String(repeating: "👩\u{200D}", count: 10_000)),
      // `make fuzz` found that this froze the find bar.
      ("e" + String(repeating: "\u{301}\u{323}", count: 20_000), ""),
      (String(repeating: "e\u{301}\u{323}\u{327}\u{334}\u{345}", count: 5_000), ""),
    ] {
      let time = try clock.measure {
        XCTAssertEqual(try Search(query).matches(in: text + "x" + query).count, 1)
      }
      // It takes 0.5 seconds at most, but CI's Macs are over three times as slow. The bugs took 7.5 or more.
      XCTAssertLessThan(time, .seconds(4), query)
    }
  }

  func testNothingIsSpecialInPlainText() throws {
    for value in UInt8(1)..<0x80 {
      let character = String(UnicodeScalar(value))
      for query in [character, "\\" + character, character + "\u{301}", "\\Q" + character] {
        XCTAssertEqual(
          try Search(query).matches(in: "ж" + query), [1..<1 + query.utf16.count],
          query.debugDescription)
      }
    }
  }

  // MARK: Regular expressions

  func testRegex() throws {
    XCTAssertEqual(
      try found(#"\b\w+(?=\()"#, in: "let x = foo(bar(1))", isRegex: true), ["foo", "bar"])
    XCTAssertEqual(try found("a.b", in: "a.b axb a\nb", isRegex: true), ["a.b", "axb"])
  }

  func testRegexMatchesAtEveryLine() throws {
    for ending in ["\n", "\r", "\r\n"] {
      let text = "one" + ending + "two"
      XCTAssertEqual(try found(#"^\w"#, in: text, isRegex: true), ["o", "t"])
      XCTAssertEqual(try found(#"\w$"#, in: text, isRegex: true), ["e", "o"])
      assertUnits(
        try replaced("^", in: text, with: "> ", isRegex: true), "> one" + ending + "> two")
    }
  }

  func testRegexAroundEmojiAndAccents() throws {
    XCTAssertEqual(try found(".", in: "a👩é", isRegex: true), ["a", "👩", "é"])
    XCTAssertEqual(try found("[👩👧]", in: "👧👦👩", isRegex: true), ["👧", "👩"])
    XCTAssertEqual(try found(#"\w+"#, in: "👩 cafe\u{301} été", isRegex: true).count, 2)
    XCTAssertEqual(
      try Search(#"\X"#, isRegex: true).matches(in: "👩‍👩‍👧e\u{301}🇷🇸"), [0..<8, 8..<10, 10..<14])
    XCTAssertEqual(try Search("b", isRegex: true).matches(in: "👩‍👩‍👧e\u{301}b"), [10..<11])
    assertUnits(try replaced("(👩)(é)", in: "a👩é", with: "$2$1", isRegex: true), "aé👩")
    assertUnits(try replaced("x*", in: "👩é", with: "-", isRegex: true), "-👩-é-")
  }

  func testBadPatterns() {
    for (pattern, message) in [
      ("(", "Parentheses don't match, at character 1."),
      ("👩e\u{301})", "Parentheses don't match, at character 3."),
      ("[a", "“[” has no closing “]”, at character 2."),
      ("a**", "This isn't a valid regular expression, at character 3."),
      (#"\p{Foo}"#, "Unknown character class, at character 7."),
      ("a\\", "Unfinished or unknown “\\” escape, at character 2."),
      ("a{", "Invalid repeat count in “{}”, at character 2."),
      ("a{2,1}", "Invalid repeat count in “{}”, at character 6."),
      ("a{99999999999}", "Invalid repeat count in “{}”, at character 12."),
      (#"(a)\2"#, "This refers to a group that doesn't exist, at character 5."),
      ("(?<n", "Invalid or unknown group name, at character 4."),
      ("(?<=a*)b", "Text before a match, in “(?<=”, needs a limited length, at character 7."),
      ("[z-a]", "This range is unfinished or in the wrong order, at character 4."),
      ("a\n(", "Parentheses don't match."),
      (#"\N{FOO}"#, "This isn't a valid regular expression."),
    ] {
      XCTAssertThrowsError(try Search(pattern, isRegex: true), pattern) {
        XCTAssertEqual($0.localizedDescription, message, pattern)
      }
      XCTAssertNoThrow(try Search(pattern), "Not a pattern in plain text")
    }
  }

  // MARK: Replacing

  func testReplaceAllIsOneEdit() throws {
    let result = try Search("b").replaceAll(in: "a b c B d", with: "$0\\n")
    XCTAssertEqual(result?.range, 2..<7)
    XCTAssertEqual(result?.text, "$0\\n c $0\\n")
    XCTAssertEqual(result?.count, 2)
    XCTAssertNil(try Search("x").replaceAll(in: "a b", with: "y"))
    XCTAssertEqual(try replaced("a", in: "banana", with: ""), "bnn")
    XCTAssertEqual(try replaced("a", in: "aaa", with: "aa"), "aaaaaa")
  }

  /// Half an emoji isn't valid text, but it can be pasted. Replacing must not repair it.
  func testReplaceAllKeepsDamagedTextBetweenMatches() throws {
    let units = Array("a".utf16) + [0xD83D] + Array("a".utf16)
    let text = NSString(characters: units, length: units.count) as String
    for isRegex in [false, true] {
      let result = try Search("a", isRegex: isRegex).replaceAll(in: text, with: "b")
      let new = try XCTUnwrap(result?.text) as NSString
      XCTAssertEqual((0..<new.length).map(new.character), [0x62, 0xD83D, 0x62])
    }
  }

  func testGroupsKeepDamagedText() throws {
    let units: [unichar] = [0x61, 0xD83D, 0x62]
    let text = NSString(characters: units, length: units.count) as String
    let result = try Search("a(.)b", isRegex: true).replaceAll(in: text, with: "$1")
    let new = try XCTUnwrap(result?.text) as NSString
    XCTAssertEqual((0..<new.length).map(new.character), [0xD83D])
  }

  func testReplaceWithGroups() throws {
    let text = "width: 10; height: 20;"
    for (new, expected) in [
      ("$2 = $1;", "10 = width; 20 = height;"),
      ("[$0]", "[width: 10;] [height: 20;]"),
      ("$3", " "),  // This group exists but took no part in the match.
      ("$1$1", "widthwidth heightheight"),
      ("$12", "width2 height2"),  // There is no group 12, so this is $1 and a 2.
      (#"\$1 \\ \n\r\t\q"#, "$1 \\ \n\r\tq $1 \\ \n\r\tq"),
      ("$ $x ${a} $", "$ $x ${a} $ $ $x ${a} $"),
      ("a\\", "a\\ a\\"),
      ("👩é", "👩é 👩é"),
    ] {
      assertUnits(
        try replaced(#"(\w+): (\d+);(x)?"#, in: text, with: new, isRegex: true), expected)
    }
    XCTAssertEqual(try replaced("a+", in: "baab", with: "[$0]", isRegex: true), "b[aa]b")
    let many = String(repeating: "(a)", count: 11) + "(b)"
    XCTAssertEqual(
      try replaced(many, in: "aaaaaaaaaaab", with: "$12$1", isRegex: true), "ba")
  }

  func testAMissingGroupIsAnError() throws {
    for (pattern, new, message) in [
      ("(a)", "$2", "There is no group 2. The last one is $1."),
      ("a", "$1", "There is no group 1. Put parentheses around a part of the pattern to make one."),
    ] {
      let search = try Search(pattern, isRegex: true)
      XCTAssertThrowsError(try search.replaceAll(in: "a", with: new)) {
        XCTAssertEqual($0.localizedDescription, message)
      }
      XCTAssertThrowsError(try search.replacement(for: 0..<1, in: "a", with: new))
    }
  }

  func testReplaceOne() throws {
    let regex = try Search(#"(?<=x)(\w)(?=y)"#, isRegex: true)
    let text = "xay xby xc"
    XCTAssertEqual(try regex.matches(in: text), [1..<2, 5..<6])
    // What is before and after the match still counts.
    XCTAssertEqual(try regex.replacement(for: 5..<6, in: text, with: "<$1>"), "<b>")
    XCTAssertEqual(try Search("b").replacement(for: 5..<6, in: text, with: "$1"), "$1")
    let lineStart = try Search("^", isRegex: true)
    XCTAssertEqual(try lineStart.replacement(for: 0..<0, in: "", with: "> "), "> ")
    XCTAssertNil(try lineStart.replacement(for: 1..<1, in: "ab", with: "> "))
  }

  func testReplaceOneFindsWhatReplaceAllFinds() throws {
    for (pattern, text) in [
      (#"\b"#, "foo"), (#"\b"#, "é👩é"), ("$", "a👩"), ("$", "a\n"), (#"\w*\b"#, "foo bar"),
      (#"\Bb"#, "ab b"), ("x*", "axx👩"), (".", "👩é"), (#"(?<=\n)"#, "a\nb\n"),
      (#"a*\b"#, "a-a"), (#"\Ga |"#, "a ba "),  // `make fuzz` found these.
    ] {
      let search = try Search(pattern, isRegex: true)
      let matches = try search.matches(in: text)
      XCTAssertFalse(matches.isEmpty, pattern)
      for match in matches {
        XCTAssertEqual(
          try search.replacement(for: match, in: text, with: "-"), "-", "\(pattern) \(match)")
      }
    }
  }

  func testReplaceOneWithTheEndOfTheLastMatch() throws {
    XCTAssertNil(try Search(#"\Ga"#, isRegex: true).replacement(for: 1..<2, in: "ba", with: "x"))
    let search = try Search(#"(\Ga)|a"#, isRegex: true)
    XCTAssertEqual(try search.replaceAll(in: "ba", with: "$1")?.text, "")
    XCTAssertEqual(try search.replacement(for: 1..<2, in: "ba", with: "$1"), "")
    XCTAssertEqual(try search.replacement(for: 0..<1, in: "ab", with: "$1"), "a")
  }

  func testReplaceOneNeverSplitsAnEmoji() throws {
    XCTAssertNil(try Search(".", isRegex: true).replacement(for: 1..<2, in: "👩", with: "x"))
    XCTAssertNil(try Search("x*", isRegex: true).replacement(for: 1..<1, in: "👩", with: "x"))
  }

  /// The text can change between finding a match and replacing it.
  func testReplaceOneRefusesWhatIsNoLongerAMatch() throws {
    for isRegex in [false, true] {
      let search = try Search("ab", isRegex: isRegex)
      for range in [0..<2, 1..<2, 2..<3, 3..<4, 3..<5, 8..<10, -1..<1] {
        XCTAssertNil(try search.replacement(for: range, in: "xxab", with: "y"), "\(range)")
      }
      XCTAssertEqual(try search.replacement(for: 2..<4, in: "xxab", with: "y"), "y")
    }
  }

  // MARK: Slow searches

  /// Cancels after 0.2 seconds and gives back how long it took to stop after that.
  private func timeToCancel(_ search: Search, in text: String) async throws -> Duration {
    let task = Task.detached { try search.matches(in: text) }
    try await Task.sleep(for: .milliseconds(200))
    let clock = ContinuousClock()
    let start = clock.now
    task.cancel()
    do {
      let matches = try await task.value
      XCTFail("Finished with \(matches.count) matches instead of being cancelled")
    } catch is CancellationError {}
    return clock.now - start
  }

  func testASlowPatternCanBeCancelled() async throws {
    for (pattern, count) in [
      ("(a+)+b", 1_000), ("(a|aa)+$b", 1_000), ("(?=(a+)+b)", 1_000), ("a*b", 100_000),
      (".*b", 2_000_000),
    ] {
      let line = String(repeating: "a", count: count)
      let time = try await timeToCancel(Search(pattern, isRegex: true), in: line)
      XCTAssertLessThan(time, .seconds(1), pattern)
    }
  }

  func testACancelledSearchGivesNoResult() async throws {
    let text = "a👩a"
    for isRegex in [false, true] {
      let search = try Search("a", isRegex: isRegex)
      let task = Task.detached {
        withUnsafeCurrentTask { $0?.cancel() }
        XCTAssertThrowsError(try search.matches(in: text)) {
          XCTAssertTrue($0 is CancellationError)
        }
        XCTAssertThrowsError(try search.replaceAll(in: text, with: "b"))
        XCTAssertThrowsError(try search.replacement(for: 0..<1, in: text, with: "b"))
      }
      try await task.value
    }
  }

  /// macOS gives up on these. Without an error, it would look as if there are no more matches.
  func testATooComplexPatternIsAnError() throws {
    let text = "ac " + String(repeating: "ab", count: 5_000_000)
    let search = try Search("(a|b)*c", isRegex: true)
    XCTAssertThrowsError(try search.matches(in: text)) {
      XCTAssertEqual($0.localizedDescription, "This pattern is too complex for this text.")
    }
    XCTAssertThrowsError(try search.replaceAll(in: text, with: ""))
  }
}
