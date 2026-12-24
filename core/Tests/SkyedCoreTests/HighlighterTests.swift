import SkyedCore
import XCTest

/// Splits an example such as `«keyword let» x` into its text and its tokens. Tokens end at line
/// breaks, so that the examples can be read line by line.
private func parse(example: String) -> (text: String, tokens: [Highlighter.Token]) {
  var text = ""
  var tokens: [Highlighter.Token] = []
  for (index, part) in example.split(separator: "«", omittingEmptySubsequences: false).enumerated()
  {
    guard index > 0 else {
      text += part
      continue
    }
    let name = part.prefix { $0 != " " }
    let end = part.firstIndex(of: "»")!
    let start = text.utf16.count
    text += part[name.endIndex..<end].dropFirst()
    tokens.append(.init(range: start..<text.utf16.count, kind: .init(rawValue: String(name))!))
    text += part[end...].dropFirst()
  }
  return (text, tokens)
}

/// The opposite of `parse`.
private func example(_ text: String, _ tokens: [Highlighter.Token]) -> String {
  let units = Array(text.utf16)
  var example = ""
  var position = 0
  for token in tokens {
    example += String(decoding: units[position..<token.range.lowerBound], as: UTF16.self)
    let lines = String(decoding: units[token.range], as: UTF16.self)
      .split(separator: "\n", omittingEmptySubsequences: false)
    example += lines.map { $0.isEmpty ? "" : "«\(token.kind.rawValue) \($0)»" }
      .joined(separator: "\n")
    position = token.range.upperBound
  }
  return example + String(decoding: units[position...], as: UTF16.self)
}

private func contents(_ path: String) throws -> String {
  let folder = URL(filePath: #filePath).deletingLastPathComponent()
  return try TextFile(contentsOf: folder.appending(path: path).standardizedFileURL).text
}

private func makeHighlighter(_ text: String, _ type: FileType) throws -> Highlighter {
  try XCTUnwrap(Highlighter(text, type: type), "\(type) is off")
}

private func memoryInUse() -> Int {
  var statistics = malloc_statistics_t()
  malloc_zone_statistics(nil, &statistics)
  return Int(statistics.size_in_use)
}

extension Highlighter {
  fileprivate func allTokens() throws -> [Token] { try XCTUnwrap(tokens(in: 0..<Int.max)) }
}

final class FileTypeTests: XCTestCase {
  func testExtensions() {
    let types: [String: FileType] = [
      "json": .json, "js": .javascript, "mjs": .javascript, "cjs": .javascript, "ts": .typescript,
      "mts": .typescript, "cts": .typescript, "rs": .rust, "md": .markdown, "markdown": .markdown,
      "html": .html, "htm": .html, "RS": .rust, "Html": .html,
    ]
    for (name, type) in types { XCTAssertEqual(FileType(fileExtension: name), type, name) }
    for name in ["", "txt", "jsx", "tsx", "rust", ".rs"] {
      XCTAssertNil(FileType(fileExtension: name), name)
    }
  }
}

final class HighlighterTests: XCTestCase {
  func testExamplesOfEveryLanguage() async throws {
    for type in FileType.allCases {
      let saved = try contents("Examples/\(type.rawValue).txt")
      let text = parse(example: saved).text
      let tokens = try await makeHighlighter(text, type).allTokens()
      XCTAssertEqual(example(text, tokens), saved)
    }
  }

  func testPartsOfATextMatchTheWhole() async throws {
    for type in FileType.allCases {
      let text = parse(example: try contents("Examples/\(type.rawValue).txt")).text
      let highlighter = try makeHighlighter(text, type)
      let all = try await highlighter.allTokens()
      XCTAssertNotEqual(all, [])
      for start in stride(from: 0, to: text.utf16.count, by: 7) {
        let part = start..<min(start + 40, text.utf16.count)
        let expected = all.filter { $0.range.overlaps(part) }
          .map { Highlighter.Token(range: $0.range.clamped(to: part), kind: $0.kind) }
        let tokens = await highlighter.tokens(in: part)
        XCTAssertEqual(tokens, expected, "\(type) \(part)")
      }
    }
  }

  func testEmptyText() async throws {
    for type in FileType.allCases {
      let tokens = try await makeHighlighter("", type).allTokens()
      XCTAssertEqual(tokens, [])
    }
  }

  func testCodeInMarkdownIsHighlightedByItsName() async throws {
    let code = ["js": "let", "JavaScript": "let", "ts": "enum", "rs": "fn", "rust,ignore": "fn"]
    for (name, keyword) in code {
      let text = "```\(name)\n\(keyword) x\n```\n"
      let tokens = try await makeHighlighter(text, .markdown).allTokens()
      XCTAssertTrue(example(text, tokens).contains("«keyword \(keyword)»«code  x»"), name)
    }
    let text = "> ```rust\n> /* a\n> b */ fn\n> ```\n"
    let tokens = try await makeHighlighter(text, .markdown).allTokens()
    XCTAssertEqual(
      example(text, tokens),
      "«markup > ```rust»\n«markup > »«comment /* a»\n«markup > »«comment b */»«code  »«keyword fn»\n«markup > ```»\n"
    )
  }

  /// A misspelled name would silently color nothing.
  func testQueriesOnlyUseKnownNames() throws {
    let known = Set(Highlighter.Token.Kind.allCases.map(\.rawValue))
      .union([
        "none", "language", "inject", "inject.html", "inject.javascript", "inject.markdown-inline",
      ])
    let names = ["json", "javascript", "typescript", "rust", "html", "markdown", "markdown-inline"]
    for name in names {
      let query = try contents("../../Sources/SkyedCore/Highlighting/Queries/\(name).scm")
      let code = query.split(separator: "\n").filter { !$0.hasPrefix(";") }.joined(separator: "\n")
      let used = Set(code.matches(of: /@([a-z.-]+)/).map { String($0.1) })
      XCTAssertFalse(used.isEmpty)
      XCTAssertEqual(used.subtracting(known), [], name)
    }
  }

  /// Without a limit on the depth, this takes minutes or runs out of stack.
  func testDeeplyNestedMarkdown() async throws {
    let fences = (3..<900).reversed().map { String(repeating: "`", count: $0) }
    let text = fences.map { $0 + "md\n" }.joined() + "# a\n"
    let start = ContinuousClock.now
    let tokens = try await makeHighlighter(text, .markdown).allTokens()
    XCTAssertNotEqual(tokens, [])
    XCTAssertLessThan(ContinuousClock.now - start, .seconds(10))
  }

  /// Every line of a quote is parsed as a separate piece. All 25,000 at once take minutes.
  func testHugeQuote() async throws {
    let line = "> some *words* here\n"
    let highlighter = try makeHighlighter(String(repeating: line, count: 25_000), .markdown)
    let start = ContinuousClock.now
    let tokens = await highlighter.tokens(in: 200_000..<200_020)
    XCTAssertEqual(
      example(
        line,
        tokens!.map {
          .init(range: $0.range.lowerBound - 200_000..<$0.range.upperBound - 200_000, kind: $0.kind)
        }), "«markup > »some «emphasis *words*» here\n")
    XCTAssertLessThan(ContinuousClock.now - start, .seconds(10))
  }

  // MARK: The limit of 1 MB

  func testSamplesOf1MBAreHighlightedAndLargerOnesAreNot() async throws {
    let samples = [
      "json": "json", "javascript": "js", "typescript": "ts", "rust": "rs", "markdown": "md",
      "html": "html",
    ]
    XCTAssertEqual(Set(samples.keys), Set(FileType.allCases.map(\.rawValue)))
    for (name, fileExtension) in samples {
      let type = try XCTUnwrap(FileType(fileExtension: fileExtension))
      let small = try contents("../../../testdata/\(name)-1mb.\(fileExtension)")
      let length = small.utf16.count
      let highlighter = try makeHighlighter(small, type)
      for part in [0..<2_000, length / 2..<length / 2 + 2_000] {
        let tokens = await highlighter.tokens(in: part)
        XCTAssertGreaterThan(Set(try XCTUnwrap(tokens).map(\.kind)).count, 3, "\(name) \(part)")
      }
      let large = try contents("../../../testdata/\(name)-2mb.\(fileExtension)")
      XCTAssertNil(Highlighter(large, type: type), name)
    }
    XCTAssertNil(
      Highlighter(try contents("../../../testdata/json-one-line-10mb.json"), type: .json))
  }

  /// The numbers in docs/decisions/002-highlighting.md. Markdown needs the most, about 81 MB.
  func testMemoryFor1MB() async throws {
    let samples = ["json-1mb.json", "javascript-1mb.js", "typescript-1mb.ts", "rust-1mb.rs"]
    for name in samples + ["markdown-1mb.md", "html-1mb.html"] {
      let url = URL(filePath: name)
      let type = try XCTUnwrap(FileType(fileExtension: url.pathExtension))
      let text = try contents("../../../testdata/\(name)")
      _ = try await makeHighlighter("", type).allTokens()
      let before = memoryInUse()
      let highlighter = try makeHighlighter(text, type)
      _ = await highlighter.tokens(in: 0..<5_000)
      let used = memoryInUse() - before
      print("Memory for \(name): \(used / 1_000_000) MB")
      XCTAssertGreaterThan(used, 10_000_000, name)
      XCTAssertLessThan(used, 100_000_000, name)
      withExtendedLifetime(highlighter) {}
    }
  }

  func testLimitCountsBytes() {
    XCTAssertNotNil(Highlighter(String(repeating: "a", count: 1_000_000), type: .markdown))
    XCTAssertNil(Highlighter(String(repeating: "a", count: 1_000_001), type: .markdown))
    XCTAssertNotNil(Highlighter(String(repeating: "я", count: 500_000), type: .markdown))
    XCTAssertNil(Highlighter(String(repeating: "я", count: 500_001), type: .markdown))
  }

  func testGrowingPastTheLimitTurnsItOffForGood() async throws {
    let highlighter = try makeHighlighter(String(repeating: " ", count: 999_998) + "1", .json)
    await highlighter.replace(0..<0, with: " ")
    var tokens = await highlighter.tokens(in: 999_990..<1_000_000)
    XCTAssertEqual(tokens, [.init(range: 999_999..<1_000_000, kind: .number)])
    await highlighter.replace(0..<0, with: " ")
    tokens = await highlighter.tokens(in: 0..<10)
    XCTAssertNil(tokens)
    await highlighter.replace(0..<900_000, with: "")
    tokens = await highlighter.tokens(in: 0..<10)
    XCTAssertNil(tokens)
  }

  // MARK: Edits

  func testEditsGiveTheSameAsStartingOver() async throws {
    let edits: [(FileType, String, String, String)] = [
      (.json, "[1, 2]", "2", "\"😀\""), (.json, "{\"a\": 1}", "1", "{\n\"b\":\ntrue}"),
      (.rust, "fn a() {}\nfn b() {}", "a() {}\n", "é() { /* */ }\n\n"),
      (.rust, "fn a() {}\n/* b */ fn c() {}", "*/", ""), (.rust, "// a\nfn b() {}", "\n", ""),
      (.html, "<script>let a</script>", "script>let", "p>let"),
      (.html, "<p>let a</p><script>let b</script>", "</p>", "<script>if</script></p>"),
      (.markdown, "a\n\n```js\nlet a\n```\n", "```js\n", ""),
      (.markdown, "- a\n- *b*\n  - c\n", "a\n", "a\n  1. **x**\n     > y\n"),
      (.markdown, "*a\n\nb*", "\n\n", "\n"),
    ]
    for (type, text, old, new) in edits {
      let highlighter = try makeHighlighter(text, type)
      _ = await highlighter.tokens(in: 0..<1)
      let range = (text as NSString).range(of: old)
      await highlighter.replace(range.lowerBound..<range.upperBound, with: new)
      let edited = (text as NSString).replacingCharacters(in: range, with: new)
      let tokens = try await highlighter.allTokens()
      let expected = try await makeHighlighter(edited, type).allTokens()
      XCTAssertEqual(example(edited, tokens), example(edited, expected))
      XCTAssertNotEqual(tokens, [])
    }
  }

  /// Broken code can look different after an edit than after opening it again, because the parser
  /// keeps what it can. Once the code is as it was, so are its colors.
  func testUndoingRandomEditsRestoresEveryExample() async throws {
    var random = Random(state: 35)
    for type in FileType.allCases {
      let saved = try contents("Examples/\(type.rawValue).txt")
      let text = parse(example: saved).text as NSString
      let highlighter = try makeHighlighter(text as String, type)
      var edited = text
      var undo: [(Range<Int>, String)] = []
      for _ in 0..<300 {
        let start = Int.random(in: 0...edited.length, using: &random)
        let old = NSRange(
          location: start, length: Int.random(in: 0...min(9, edited.length - start), using: &random)
        )
        let from = Int.random(in: 0...text.length - 9, using: &random)
        let new = text.substring(
          with: NSRange(location: from, length: Int.random(in: 0...9, using: &random)))
        undo.append((start..<start + (new as NSString).length, edited.substring(with: old)))
        edited = edited.replacingCharacters(in: old, with: new) as NSString
        await highlighter.replace(old.lowerBound..<old.upperBound, with: new)
        guard Bool.random(using: &random) else { continue }
        var end = 0
        for token in try await highlighter.allTokens() {
          XCTAssertTrue(token.range.lowerBound >= end && !token.range.isEmpty)
          end = token.range.upperBound
        }
        XCTAssertLessThanOrEqual(end, edited.length)
      }
      for (range, old) in undo.reversed() {
        await highlighter.replace(range, with: old)
        if Bool.random(using: &random) { _ = await highlighter.tokens(in: 0..<100) }
      }
      let tokens = try await highlighter.allTokens()
      XCTAssertEqual(example(text as String, tokens), saved)
    }
  }
}
