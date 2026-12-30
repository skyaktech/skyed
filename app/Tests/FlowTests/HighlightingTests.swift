import Driver
import Foundation
import Testing

@Suite final class HighlightingTests {
  private let skyed: Skyed
  init() throws { skyed = try Skyed() }
  deinit { skyed.delete() }

  private static let keyword = "keyword"
  private static let type = "type"
  private static let number = "number"
  private static let string = "string"
  private static let comment = "secondary"

  // MARK: Flow 6

  private func saveAs(_ name: String) -> [Step] {
    let new = skyed.folder.appending(path: name)
    return [.press("cmd+shift+s"), .choose(path: new.path), .seeFile(name)]
  }

  @Test(arguments: ["toml", "yaml", "yml"])
  func configurationFiles(_ ext: String) throws {
    let separator = ext == "toml" ? " = " : ": "
    let text = "name\(separator)\"Skyed\"\nport\(separator)80\nactive\(separator)true # ok\n"
    let colors: [Step] = [
      .seeColor(of: "name", "property"), .seeColor(of: "\"Skyed\"", Self.string),
      .seeColor(of: "80", Self.number), .seeColor(of: "true", Self.number),
      .seeColor(of: "# ok", Self.comment),
    ]
    try checkColors(colors, in: text, ext: ext, commenting: "name", with: "# ")
  }

  @Test(arguments: ["sh", "bash", "zsh", "py", "pyi", "pyw", "css", "swift"])
  func sourceFiles(_ ext: String) throws {
    let (text, prefix, word, color): (String, String, String, String)
    switch ext {
    case "css":
      (text, prefix, word, color) = ("a { content: \"Hi\"; } /**/", "/* ", "content", "property")
    case "swift": (text, prefix, word, color) = ("let s = \"Hi\"", "// ", "let", Self.keyword)
    case "py", "pyi", "pyw":
      (text, prefix, word, color) = ("def hi(): return \"Hi\"", "# ", "def", Self.keyword)
    default: (text, prefix, word, color) = ("echo \"Hi\"", "# ", "echo", "function")
    }
    let colors: [Step] = [.seeColor(of: word, color), .seeColor(of: "\"Hi\"", Self.string)]
    try checkColors(colors, in: text, ext: ext, commenting: word, with: prefix)
  }

  private func checkColors(
    _ colors: [Step], in text: String, ext: String, commenting word: String, with prefix: String
  ) throws {
    let file = try skyed.file("source.\(ext)", Data(text.utf8))
    let steps: [[Step]] = [
      [.see(.window)], colors,
      [.type(prefix), .seeColor(of: word, Self.comment), .press("cmd+z")], colors,
      saveAs("plain.txt"), [.seeColor(of: word, nil)], saveAs("copy.\(ext)"), colors,
    ]
    _ = try skyed.open([file], steps.flatMap(\.self))
    #expect(try Data(contentsOf: skyed.folder.appending(path: "copy.\(ext)")) == Data(text.utf8))
  }

  @Test func flow6SaveAsSwitchesTheHighlighting() throws {
    let file = try skyed.file("notes.txt", Data("let a = null; // b\n".utf8))
    let steps: [[Step]] = [
      [.see(.window), .seeColor(of: "let", nil)],
      saveAs("new.rs"),
      [.seeColor(of: "let", Self.keyword), .seeColor(of: "null", nil)],
      saveAs("new.js"),
      [.seeColor(of: "null", Self.number), .seeColor(of: "// b", Self.comment)],
      saveAs("new.json"),
      [.seeColor(of: "let", nil), .seeColor(of: "null", Self.number)],
      saveAs("new.txt"),
      [.seeColor(of: "null", nil), .type("x"), .seeColor(of: "null", nil)],
    ]
    _ = try skyed.open([file], steps.flatMap(\.self))
  }

  // MARK: Flow 10

  /// macOS takes both for videos.
  @Test(arguments: ["ts", "mts"])
  func flow10OpensAsTypeScript(_ fileExtension: String) throws {
    let text = "interface A { b: number }\n"
    let file = try skyed.file("code.\(fileExtension)", Data(text.utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .seeColor(of: "interface", Self.keyword),
        .seeColor(of: "number", Self.type), .seeColor(of: "{", nil),
      ])
    #expect(seen[0].text == text)
  }

  // MARK: Typing

  /// First in a comment or string, then in the next line, which breaks the syntax.
  @Test(arguments: [
    ("rust-1mb.rs", "/* text */", comment), ("typescript-1mb.ts", "/* text */", comment),
    ("json-1mb.json", "[\"text\",", string), ("markdown-1mb.md", "`text`\n", string),
  ])
  func typingIn1MBDoesNotFlicker(_ sample: String, _ start: String, _ color: String) throws {
    let new = sample.hasSuffix(".md") ? "`k`" : "\"k\""
    let folder = URL(filePath: #filePath).appending(path: "../../../../testdata").standardized
    let text = try String(contentsOf: folder.appending(path: sample), encoding: .utf8)
    // With room for what is typed, because highlighting stops above 1 MB.
    let file = try skyed.file(sample, Data((start + text.dropLast(100)).utf8))
    let middle = start.distance(from: start.startIndex, to: start.firstIndex(of: "x")!)
    let seen = try skyed.open(
      [file],
      [.see(.window), .seeColor(of: "text", color)]
        + Array(repeating: .press("right"), count: middle)
        + [
          .watch(typing: "a b"), .press("down"), .watch(typing: "\(new) ["),
          .seeColor(of: new, Self.string),
        ])
    #expect(seen[1].text.contains("tea bxt"))
    #expect(seen[1].flickers + seen[2].flickers == [])
    // Far above the limit, because this build isn't optimized and other tests run at the same time.
    // It still notices if typing waits for the parser. `make bench` measures the real time.
    let times = (seen[1].keyMilliseconds + seen[2].keyMilliseconds).sorted()
    #expect(times.count == 8)
    #expect(times[4] < 100)
  }

  /// The parser has to get every edit, in order.
  @Test func colorsFollowFastTypingAndUndo() throws {
    let file = try skyed.file("code.rs", Data("let a = 1;\nfn b() { 22 }\n".utf8))
    _ = try skyed.open(
      [file],
      [
        .see(.window), .seeColor(of: "22", Self.number), .type("struct S; /* é👩‍👩‍👧 */ "),
        .seeColor(of: "struct", Self.keyword), .seeColor(of: "/* é👩‍👩‍👧 */", Self.comment),
        .seeColor(of: "let", Self.keyword), .seeColor(of: "22", Self.number),
        .press("return"), .type("/* "), .seeColor(of: "22", Self.comment),
        .press("cmd+z"), .press("cmd+z"), .seeColor(of: "22", Self.number),
        .seeColor(of: "fn", Self.keyword), .press("cmd+a"), .press("cmd+x"),
        .copy("\"a\" 5"), .press("cmd+v"), .seeColor(of: "\"a\"", Self.string),
        .seeColor(of: "5", Self.number),
      ])
  }

  /// Colors aren't part of the text, so they don't count as an edit.
  @Test func colorsAreNotAnEdit() throws {
    let file = try skyed.file("code.rs", Data("let a = 1;\n".utf8))
    let seen = try skyed.open(
      [file], [.see(.window), .seeColor(of: "let", Self.keyword), .see(.window)])
    #expect(!seen[1].isEdited)
    #expect(!seen[1].canUndo)
  }

  // MARK: Big files

  @Test func highlightsWhatIsScrolledIntoView() throws {
    let text = String(repeating: "let a = 1;\n", count: 50_000) + "const END: u8 = 2;"
    let file = try skyed.file("long.rs", Data(text.utf8))
    _ = try skyed.open(
      [file],
      [
        .see(.window), .seeColor(of: "let", Self.keyword), .press("cmd+a"), .press("right"),
        .seeColor(of: "const", Self.keyword),
      ])
  }

  /// Undo and saving start it again once the text is small enough.
  @Test func highlightingStopsAbove1MB() throws {
    let line = "let a = 1;\n"
    let text = line + String(repeating: " ", count: 1_000_000 - line.utf8.count)
    let file = try skyed.file("limit.rs", Data(text.utf8))
    let big = try skyed.file("big.rs", Data((text + " ").utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .seeColor(of: "let", Self.keyword), .type(" "), .seeColor(of: "let", nil),
        .press("cmd+z"), .seeColor(of: "let", Self.keyword), .type(" "),
        .seeColor(of: "let", nil), .press("delete"), .press("cmd+s"),
        .seeColor(of: "let", Self.keyword),
        .press("cmd+o"), .choose(path: big.path), .seeFile("big.rs"), .watch(typing: " "),
        .seeColor(of: "let", nil),
      ])
    #expect(seen.count == 3)
  }
}
