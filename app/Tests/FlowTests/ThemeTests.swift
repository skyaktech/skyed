import Driver
import Foundation
import Testing

@Suite final class ThemeTests {
  private let skyed: Skyed
  init() throws { skyed = try Skyed() }
  deinit { skyed.delete() }

  private static let rust = """
    // A comment
    #[derive(Debug)]
    struct Point { x: u8 }
    fn main() { let text = "a\\n"; call(1, true); }

    """
  private static let markdown = """
    # Heading

    Plain *emphasis* and **strong** with `code` and [a link](https://example.com).

    """
  private static let html = "<!-- A comment -->\n<p class=\"a\">Text &amp; more</p>\n"

  // MARK: Following macOS

  /// Also the find bar, and a tab that is behind another one.
  @Test func themesSwitchWithMacOS() throws {
    let files = [
      try skyed.file("a.rs", Data(Self.rust.utf8)), try skyed.file("b.md", Data("# B\n".utf8)),
    ]
    let seen = try skyed.open(
      files,
      [
        .see(.window), .front("a.rs"), .seeFile("a.rs"), .seeColor(of: "struct", "keyword"),
        .press("cmd+f"), .type("struct"), .push("Match Case"), .seeFind("1 of 1"),
        .switchMacOS(dark: false), .seeTexts(dark: false),
        .switchMacOS(dark: true), .seeTexts(dark: true),
        .press("ctrl+tab"), .seeFile("b.md"), .seeTexts(dark: true),
        .switchMacOS(dark: false), .seeTexts(dark: false),
        .press("ctrl+tab"), .seeFile("a.rs"), .seeTexts(dark: false),
      ])
    let themes = seen.filter { !$0.texts.isEmpty }
    #expect(themes.map(\.title) == ["a.rs", "a.rs", "b.md", "b.md", "a.rs"])
    for (seen, isDark) in zip(themes, [false, true, true, false, false]) {
      // The pushed button is blue in both.
      let backgrounds = seen.texts.filter { $0.text != "Aa" }.map(\.background)
      #expect(backgrounds.allSatisfy { ($0.max()! < 128) == isDark }, "\(seen.texts)")
      #expect(seen.texts.allSatisfy { $0.contrast >= 4.5 }, "\(seen.texts)")
      #expect(!seen.isEdited && !seen.canUndo)
    }
    #expect(themes[4].texts == themes[0].texts)
  }

  // MARK: Contrast

  @Test(arguments: [false, true])
  func allTextCanBeRead(dark: Bool) throws {
    let files = [
      try skyed.file("a.rs", Data(Self.rust.utf8)),
      try skyed.file("b.md", Data(Self.markdown.utf8)),
      try skyed.file("c.html", Data(Self.html.utf8)),
    ]
    var steps: [Step] = [.see(.window), .switchMacOS(dark: dark)]
    for (name, text, color) in [
      ("a.rs", "struct", "keyword"), ("b.md", "code", "string"), ("c.html", "class", "property"),
    ] {
      steps += [
        .front(name), .seeFile(name), .seeColor(of: text, color), .seeTexts(dark: dark),
        // Selected, and still selected while the find bar has the focus.
        .press("cmd+a"), .seeTexts(dark: dark), .press("cmd+f"), .seeTexts(dark: dark),
        .press("escape"),
      ]
    }
    steps += [
      .press("cmd+f"), .type("p"), .push("Match Case"), .seeFind("1 of 3"), .seeTexts(dark: dark),
      .push("Regular Expression"), .type("("), .seeTexts(dark: dark),
      // Several keys for one character, such as in Japanese, in the middle of a tag.
      .press("escape"), .compose("kana"), .seeTexts(dark: dark),
    ]
    let seen = try skyed.open(files, steps).filter { !$0.texts.isEmpty }
    let texts = seen.flatMap(\.texts)

    #expect(texts.filter { $0.contrast < 4.5 } == [])
    // Every color is in there, and so is everything else that shows text.
    #expect(
      Set(texts.compactMap(\.color)) == [
        "keyword", "type", "function", "property", "string", "number", "emphasis", "secondary",
      ])
    #expect(
      Set(texts.map(\.text)).isSuperset(of: [
        "1", "Plain", "Find", "Replace With", "p", "1 of 3", "Aa", ".*", "Done", "Replace All",
      ]))
    #expect(texts.contains { $0.text.contains("kana") })
    // Not selected, selected, and selected without the focus.
    let backgrounds = seen.prefix(3).map { $0.texts.first { $0.text == "struct" }?.background }
    #expect(Set(backgrounds).count == 3)
  }
}
