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
      "toml": .toml, "TOML": .toml, "yaml": .yaml, "yml": .yaml, "Yml": .yaml,
      "sh": .shell, "bash": .shell, "ZSH": .shell, "py": .python, "pyi": .python, "pyw": .python,
      "CSS": .css, "swift": .swift,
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
        "none", "language", "inject", "inject.css", "inject.html", "inject.javascript",
        "inject.markdown-inline",
      ])
    let names = FileType.allCases.map(\.rawValue) + ["markdown-inline"]
    for name in names {
      let query = try contents("../../Sources/SkyedCore/Highlighting/Queries/\(name).scm")
      let code = query.split(separator: "\n").filter { !$0.hasPrefix(";") }.joined(separator: "\n")
      // CSS also has quoted literals such as "@media".
      let used = Set(code.matches(of: /\s@([a-z.-]+)/).map { String($0.1) })
      XCTAssertFalse(used.isEmpty)
      XCTAssertEqual(used.subtracting(known), [], name)
    }
  }

  /// Without a limit on the depth, this takes minutes or runs out of stack.
  func testDeeplyNestedMarkdown() async throws {
    let fences = (3..<600).reversed().map { String(repeating: "`", count: $0) }
    let text = fences.map { $0 + "md\n" }.joined() + "# a\n"
    let start = ContinuousClock.now
    let tokens = try await makeHighlighter(text, .markdown).allTokens()
    XCTAssertNotEqual(tokens, [])
    XCTAssertLessThan(ContinuousClock.now - start, .seconds(10))
  }

  /// Every line of a quote is a separate piece to parse. All 25,000 at once take minutes.
  func testHugeQuote() async throws {
    let line = "> let some = true;\n"
    let text = "> ```js\n" + String(repeating: line, count: 25_000)
    let start = 8 + 10_000 * line.utf16.count
    let clock = ContinuousClock.now
    let highlighter = try makeHighlighter(text, .markdown)
    let tokens = await highlighter.tokens(in: start..<start + line.utf16.count)
    XCTAssertEqual(tokens?.map(\.kind), [.markup, .keyword, .code, .constant, .code])
    XCTAssertLessThan(ContinuousClock.now - clock, .seconds(10))
  }

  /// The parser calls itself for every level, so these overflowed the stack and crashed.
  func testDeepNestingDoesNotCrash() async throws {
    let texts: [(FileType, String)] = [
      (.javascript, "{a:"), (.typescript, "{a:"), (.markdown, "~~a "), (.markdown, "*a **b "),
    ]
    for (type, part) in texts {
      let text = String(repeating: part, count: 60_000 / part.count)
      let tokens = try await makeHighlighter(text, type).tokens(in: 0..<100)
      XCTAssertNotNil(tokens)
    }
  }

  /// Every highlighter has a thread. Closing a file has to end it.
  func testThreadsEndWithTheirHighlighters() async throws {
    func threadCount() -> Int {
      var threads: thread_act_array_t?
      var count = mach_msg_type_number_t()
      task_threads(mach_task_self_, &threads, &count)
      let size = vm_size_t(Int(count) * MemoryLayout<thread_t>.stride)
      vm_deallocate(mach_task_self_, vm_address_t(bitPattern: threads), size)
      return Int(count)
    }
    let before = threadCount()
    var highlighters: [Highlighter] = []
    for _ in 0..<50 { highlighters.append(try makeHighlighter("1", .json)) }
    for highlighter in highlighters { _ = await highlighter.tokens(in: 0..<1) }
    XCTAssertGreaterThan(threadCount(), before + 40)
    highlighters = []
    for _ in 0..<100 where threadCount() > before + 10 {
      try await Task.sleep(for: .milliseconds(50))
    }
    XCTAssertLessThanOrEqual(threadCount(), before + 10)
  }

  func testOnlyHugeParagraphsStayPlain() async throws {
    for (count, expected) in [(2_000, [Highlighter.Token.Kind.emphasis]), (2_001, [])] {
      let text = "*a* b" + String(repeating: "aaaa ", count: count - 1)
      let tokens = try await makeHighlighter(text, .markdown).allTokens()
      XCTAssertEqual(tokens.map(\.kind), expected)
    }
  }

  func testHTMLInAQuote() async throws {
    let text = "> <script>\n> const a = 1\n> const b = /* x\n> y */ 2\n> </script>\n"
    let tokens = try await makeHighlighter(text, .markdown).allTokens()
    XCTAssertEqual(
      example(text, tokens),
      """
      «markup > »«tag <script>»
      «markup > »«keyword const» a = «number 1»
      «markup > »«keyword const» b = «comment /* x»
      «markup > »«comment y */» «number 2»
      «markup > »«tag </script>»

      """)
  }

  func testWindowsLineEndings() async throws {
    func kinds(_ text: String, _ type: FileType) async throws -> [Highlighter.Token.Kind?] {
      var kinds = [Highlighter.Token.Kind?](repeating: nil, count: text.utf16.count)
      for token in try await makeHighlighter(text, type).allTokens() {
        for index in token.range { kinds[index] = token.kind }
      }
      return zip(text.utf16, kinds).filter { $0.0 != 13 && $0.0 != 10 }.map(\.1)
    }
    for type in FileType.allCases {
      let text = parse(example: try contents("Examples/\(type.rawValue).txt")).text
      let expected = try await kinds(text, type)
      let windows = try await kinds(
        text.split(separator: "\n", omittingEmptySubsequences: false)
          .joined(separator: "\r\n"), type)
      XCTAssertEqual(windows, expected, type.rawValue)
    }
  }

  // MARK: The limit of 1 MB

  func testSamplesOf1MBAreHighlightedAndLargerOnesAreNot() async throws {
    let samples = [
      "json": "json", "javascript": "js", "typescript": "ts", "rust": "rs", "markdown": "md",
      "html": "html", "toml": "toml", "yaml": "yaml",
      "shell": "sh", "python": "py", "css": "css", "swift": "swift",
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
    let samples = [
      "json-1mb.json", "javascript-1mb.js", "typescript-1mb.ts", "rust-1mb.rs",
      "markdown-1mb.md", "html-1mb.html", "toml-1mb.toml", "yaml-1mb.yaml",
      "shell-1mb.sh", "python-1mb.py", "css-1mb.css", "swift-1mb.swift",
    ]
    for name in samples {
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
      await highlighter.replace(0..<0, with: "x")
      XCTAssertLessThan(memoryInUse() - before, 5_000_000, "\(name) above the limit")
    }
  }

  func testLimitCountsBytes() {
    XCTAssertNotNil(Highlighter(String(repeating: "a", count: 1_000_000), type: .markdown))
    XCTAssertNil(Highlighter(String(repeating: "a", count: 1_000_001), type: .markdown))
    XCTAssertNotNil(Highlighter(String(repeating: "я", count: 500_000), type: .markdown))
    XCTAssertNil(Highlighter(String(repeating: "я", count: 500_001), type: .markdown))
  }

  func testLimitCountsBytesAfterAnEdit() async throws {
    let highlighter = try makeHighlighter(String(repeating: "я", count: 499_999), .json)
    await highlighter.replace(0..<0, with: "я")
    var tokens = await highlighter.tokens(in: 0..<10)
    XCTAssertNotNil(tokens)
    await highlighter.replace(0..<0, with: "я")
    tokens = await highlighter.tokens(in: 0..<10)
    XCTAssertNil(tokens)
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
      (.toml, "key = 1\n", "1", "\"value\" # note"),
      (.yaml, "key: 'value'\n", "'value'", "true # note"),
      (.shell, "echo 'hi'\n", "'hi'", "\"$name\""),
      (.python, "def title():\n    pass\n", "pass", "return 'hi'"),
      (.css, ".item { color: red; }", "red", "#0af"),
      (.swift, "let x = 1\n", "1", "\"hello\" // hi"),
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
