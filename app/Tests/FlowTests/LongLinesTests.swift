import AppKit
import Driver
import Foundation
import Testing

@testable import Skyed

/// 10 MB of JSON on one line. `make test-app` runs these with the 100 MB ones, after all others.
/// PLAN.md has no limits for scrolling and resizing, and this build isn't optimized. So these only
/// catch a window that gets stuck. Before step 6.2, every key took up to a second.
@Suite(.serialized) final class LongLinesTests {
  private let skyed: Skyed
  init() throws { skyed = try Skyed() }
  deinit { skyed.delete() }

  private static func json() throws -> Data {
    let folder = URL(filePath: #filePath).appending(path: "../../../../testdata").standardized
    return try Data(contentsOf: folder.appending(path: "json-one-line-10mb.json"))
  }

  /// Other programs can get in the way of one.
  private func isSmooth(_ seen: Seen) -> Bool {
    seen.responseMilliseconds.count { $0 > Skyed.noticeable } <= 1
  }

  /// The first row has the number of the line, and the others are the rest of it.
  private func isOneLine(_ seen: Seen) -> Bool {
    !seen.rows.isEmpty && seen.rows.allSatisfy { $0.number == ($0.start == 0 ? "1" : nil) }
  }

  private static let keys =
    ["a", "b", "delete", "left", "right", "up", "down", "shift+down", "c", "cmd+z", "x", "y"]

  @Test func typingIsNotSlowAnywhereInTheLine() throws {
    let original = try Self.json()
    let file = try skyed.file("line.json", original)
    let length = String(decoding: original, as: UTF8.self).utf16.count
    let places = [0, 1_000, length / 2, length - 1]
    let seen = try skyed.open(
      [file],
      [.see(.window)]
        + places.flatMap { [.clickText($0), .press("x"), .watchKeys(Self.keys)] as [Step] })
    for each in seen[1...] {
      #expect(isSmooth(each), "\(each.responseMilliseconds)")
      #expect(isOneLine(each))
      #expect(each.isEdited)
    }
    #expect(seen[0].memoryMB < 250, "Opening lays out only what is visible")
  }

  @Test func inputMethodsAndVoiceOverWorkInTheLine() throws {
    let original = try Self.json()
    let file = try skyed.file("line.json", original)
    let units = Array(String(decoding: original, as: UTF8.self).utf16)
    let middle = units.count / 2
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .clickText(middle), .press("x"), .compose("に"), .compose("日本"),
        .insert("日本", replacing: 0), .insert("é", replacing: 1), .hearLine, .press("cmd+s"),
        .see(.window),
      ])
    let expected = units[..<middle] + Array("x日é".utf16) + units[middle...]
    #expect(try Data(contentsOf: file) == Data(String(decoding: expected, as: UTF16.self).utf8))
    let line = try #require(seen[1].spokenLine)
    #expect(line.number == 1)
    #expect(line.text.contains("é"), "Reads the row with the cursor")
    #expect(line.text.count < 400)
    #expect(seen[1].cursorIsVisible)
  }

  @Test func scrollingIsSmoothAndNothingIsLost() throws {
    let original = try Self.json()
    let file = try skyed.file("line.json", original)
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .watchScroll(100, times: 20), .settle,
        .watchScroll(90_000, times: 25), .watchScroll(-90_000, times: 25),
        .press("cmd+down"), .watchKeys(["a", "return", "b"]), .watchSave, .settle,
        // Splits the line in two and puts it together again.
        .clickText(1_000), .watchKeys(["return", "cmd+z"]), .settle,
        .watchKeys(["cmd+down", "cmd+up", "cmd+down"]),
      ])
    for each in [seen[1], seen[3], seen[4], seen[5], seen[8], seen[10]] {
      #expect(isSmooth(each), "\(each.responseMilliseconds)")
    }
    #expect(seen[3].rows.last?.start ?? 0 > 9_800_000, "Reached the end")
    #expect(seen[4].rows.first?.start == 0)
    #expect(seen[5].rows.last?.number == "2")
    #expect(seen[10].cursorIsVisible)
    #expect(try Data(contentsOf: file).elementsEqual(original + Data("a\nb".utf8)))
    #expect(seen.allSatisfy { $0.memoryMB < 500 }, "\(seen.map(\.memoryMB))")
  }

  @Test func resizingAndSearchingAreNotSlow() throws {
    let file = try skyed.file("line.json", Self.json())
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .resize(width: 600), .watchKeys(["a"]), .resize(width: 1000),
        .watchKeys(["b"]), .settle, .watchScroll(1_000_000, times: 1), .resize(width: 1300),
        .watchScroll(1, times: 5), .press("cmd+f"), .watchSearch(typing: "\"id\":70000,"),
        .see(.window), .watchKeys(["escape", "x", "y", "left"]),
      ])
    for each in [seen[1], seen[2], seen[4], seen[5], seen[8]] {
      #expect(isSmooth(each), "\(each.responseMilliseconds)")
      #expect(isOneLine(each))
    }
    #expect(seen[5].rows.first?.start ?? 0 > 1_000_000)
    #expect(seen[6].findStatus == "1 of 1")
    #expect(seen[7].selection == "\"id\":70000,")
    #expect(seen[7].cursorIsVisible)
  }

  @Test func severalLongLinesAndDeletingThemAll() throws {
    // A key in the first line must not make Skyed forget the others.
    let long = String(decoding: try Self.json().prefix(2_000_000), as: UTF8.self)
    let text = (1...4).map { "short \($0)\n\(long)\n" }.joined()
    let file = try skyed.file("lines.json", Data(text.utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .settle, .watchKeys(["x"]), .settle, .watchScroll(400_000, times: 4),
        // The key makes the layout in the background start again. Then its text is gone.
        .settle, .press("y"), .press("cmd+a"), .press("delete"), .settle, .press("cmd+z"),
        .press("right"),
        .settle, .watchScroll(-400_000, times: 4), .press("cmd+z"), .press("cmd+z"),
        .see(.window),
      ])
    #expect(isSmooth(seen[4]), "\(seen[4].responseMilliseconds)")
    #expect(seen[5].rows.last?.number == "9")
    #expect(seen[6].rows.map(\.number) == ["1"])
    #expect(isSmooth(seen[8]), "\(seen[8].responseMilliseconds)")
    #expect(seen[8].rows.prefix(2).map(\.number) == ["1", "2"])
    #expect(!seen[9].isEdited)
  }

  // MARK: Rows

  private struct Fragment: Equatable {
    var glyphs: NSRange
    var rect: NSRect
    var used: NSRect
  }

  @MainActor private func rows(_ view: TextView) -> [Fragment] {
    let layoutManager = view.layoutManager!
    layoutManager.ensureLayout(for: view.textContainer!)
    var rows: [Fragment] = []
    let all = NSRange(location: 0, length: layoutManager.numberOfGlyphs)
    layoutManager.enumerateLineFragments(forGlyphRange: all) { rect, used, _, glyphs, _ in
      rows.append(Fragment(glyphs: glyphs, rect: rect, used: used))
    }
    return rows
  }

  @MainActor private func view(_ text: String, inParts: Bool) -> TextView {
    let (view, layoutManager) = TextView.make()
    if !inParts { layoutManager.typesetter = NSATSTypesetter() }
    view.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
    view.load(text)
    return view
  }

  /// Skyed lays out long lines in parts. That must not show.
  @Test(arguments: [
    "word and another ", "{\"id\":1,\"name\":\"Мила\"},", "nospacesatall", "日本語のテキスト。",
    "👋🏽e\u{301}🇷🇸 ", "tab\tand\ttab", "שלום עולם ", "a\u{2028}b ",
    "{\"id\":1,\"name\":\"שלום עולם\",\"city\":\"القاهرة\"},",
  ])
  @MainActor func rowsAreTheSameAsWithoutParts(_ piece: String) {
    let long = String(repeating: piece, count: 30_000 / piece.utf16.count)
    for lineBreak in ["\n", "\r\n", "\r"] {
      let text = ["short", long, "", long + "x", "end", ""].joined(separator: lineBreak)
      let views = [true, false].map { view(text, inParts: $0) }
      #expect(rows(views[0]) == rows(views[1]))
      for (position, new) in [(9, "x"), (15_000, "yy "), (40_000, lineBreak), (20_000, "")] {
        for view in views {
          view.insertText(new, replacementRange: NSRange(location: position, length: 1))
        }
        #expect(rows(views[0]) == rows(views[1]), "\(position)")
      }
    }
  }

  /// A line can end just before, at or after the end of a part.
  @Test(arguments: ["\n", "\r\n", "\r"])
  @MainActor func rowsAreTheSameWhereALineEndsWithAPart(_ lineBreak: String) {
    let lines = (3_990...4_010).map { String(repeating: "word ", count: 802).prefix($0) }
    let text = lines.joined(separator: lineBreak)
    let views = [true, false].map { view(text, inParts: $0) }
    #expect(rows(views[0]) == rows(views[1]))
  }

  /// Here a part often ends inside a word that no longer fits in its row once all of it is there.
  @Test @MainActor func rowsOfRealJSONAreTheSameAsWithoutParts() throws {
    let text = String(String(decoding: try Self.json(), as: UTF8.self).prefix(1_000_000))
    let views = [true, false].map { view(text, inParts: $0) }
    let whole = rows(views[1])
    #expect(rows(views[0]) == whole)
    // As in the background, with parts of every size.
    let layoutManager = views[0].layoutManager as! LayoutManager
    let typesetter = layoutManager.typesetter as! Typesetter
    let all = NSRange(location: 0, length: text.utf16.count)
    layoutManager.invalidateLayout(forCharacterRange: all, actualCharacterRange: nil)
    var (end, count) = (0, 1)
    while end < all.length {
      end = typesetter.layOut(end..<all.length, for: layoutManager, rows: count)
      count = count % 97 + 5
    }
    #expect(rows(views[0]) == whole)
  }
}
