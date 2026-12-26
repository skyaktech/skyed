import Driver
import Foundation
import Testing

/// The limits are in PLAN.md. `make bench` measures how long opening and typing take, because this
/// build isn't optimized. So the times here only catch a window that gets stuck. Memory is about the
/// same in both builds.
///
/// They run one after the other, and `make test-app` runs them after all other tests. Together they
/// are too much for the Mac that CI uses.
@Suite(.serialized) final class BigFilesTests {
  private let skyed: Skyed
  init() throws { skyed = try Skyed() }
  deinit { skyed.delete() }

  private static let memoryLimitMB = 500.0

  /// JSON has more lines than Rust, so it needs more memory.
  private static func json() throws -> Data {
    let folder = URL(filePath: #filePath).appending(path: "../../../../testdata").standardized
    return try Data(contentsOf: folder.appending(path: "json-100mb.json"))
  }

  private func open(_ file: URL, _ steps: [Step]) throws -> [Seen] {
    try skyed.open([file], steps, within: 150)
  }

  /// Doesn't use ==, because a failure would print all of it.
  private func has(_ expected: Data, _ file: URL) throws -> Bool {
    try Data(contentsOf: file).elementsEqual(expected)
  }

  /// Where AppKit first has to look at all text up to a place, every jump takes 100 ms or more. Other
  /// programs can get in the way of a few.
  private func isSmooth(_ seen: Seen) -> Bool {
    seen.responseMilliseconds.count { $0 > Skyed.noticeable } <= 5
  }

  @Test func a100MBFileOpensScrollsEditsAndSaves() throws {
    let original = try Self.json()
    let file = try skyed.file("big.json", original)
    let seen = try open(
      file,
      [
        .see(.window), .settle,
        // Drags the scroller to the end, through places that weren't shown before, and back.
        .watchScroll(2_000_000, times: 50), .watchScroll(-2_000_000, times: 50),
        .watchKeys(["a", "return", "b", "delete", "cmd+down", "c", "return", "d"]), .watchSave,
        .settle,
      ])
    #expect(seen[0].rows.first?.number == "1")
    #expect(seen[2].rows.last?.number == "\(original.count { $0 == 10 } + 1)", "Reached the end")
    #expect(seen[3].rows.first?.number == "1")
    #expect(seen[4].cursorIsVisible)
    #expect(!seen[5].isEdited)
    #expect(try has(Data("a\n".utf8) + original + Data("c\nd".utf8), file))

    #expect(seen[1].memoryMB < Self.memoryLimitMB, "After opening")
    #expect(seen[6].memoryMB < Self.memoryLimitMB, "After scrolling, typing and saving")
    #expect(isSmooth(seen[2]), "\(seen[2].responseMilliseconds)")
    #expect(isSmooth(seen[3]), "\(seen[3].responseMilliseconds)")
    // An edit at one end of the file and then at the other updates millions of line numbers. That
    // takes 10 ms, but almost a second in this build on the Mac that CI uses.
    #expect(seen[4].responseMilliseconds.max()! < 2000, "\(seen[4].responseMilliseconds)")
    #expect(seen[5].responseMilliseconds.max()! < 3000, "\(seen[5].responseMilliseconds)")
  }

  /// To number the rows, AppKit would lay out all text before the cursor.
  @Test func voiceOverReadsLinesOfA100MBFile() throws {
    let original = try Self.json()
    let file = try skyed.file("big.json", original)
    let seen = try open(
      file,
      [
        .see(.window), .hearLine, .clickText(50_000_000), .hearLine, .press("cmd+down"),
        .type("x"), .hearLine, .settle,
      ])
    let lines = original.count { $0 == 10 } + 1
    #expect(seen[1].spokenLine == SpokenLine(number: 1, text: "[\n"))
    #expect((2..<lines).contains(seen[2].spokenLine!.number))
    #expect(seen[3].spokenLine == SpokenLine(number: lines, text: "x"))
    let times = seen[1...3].flatMap(\.responseMilliseconds)
    #expect(times.max()! < 1000, "\(times)")
    #expect(seen[4].memoryMB < Self.memoryLimitMB)
  }

  /// Skyed checks the fonts of the whole text after opening it. That must not slow down the keys.
  @Test func typingRightAfterOpening100MBIsNotSlow() throws {
    let file = try skyed.file("big.json", Self.json())
    let keys = Array(repeating: "x", count: 300)
    let seen = try open(file, [.see(.window), .clickText(30_000_000), .watchKeys(keys)])
    #expect(isSmooth(seen[1]), "\(seen[1].responseMilliseconds)")
  }

  @Test func deletingAndRestoring100MBStaysWithinTheMemoryLimit() throws {
    let original = try Self.json()
    let file = try skyed.file("big.json", original)
    let seen = try open(
      file,
      [
        .see(.window), .press("cmd+a"), .press("delete"), .settle, .press("cmd+z"),
        .press("right"), .type("x"), .watchSave, .settle, .watchScroll(-2_000_000, times: 50),
      ])
    #expect(seen[1].rows.map(\.number) == ["1"], "Everything is deleted")
    #expect(seen[1].memoryMB < Self.memoryLimitMB, "While only undo has the text")
    #expect(try has(original + Data("x".utf8), file))
    #expect(seen[3].memoryMB < Self.memoryLimitMB)
    #expect(seen[4].rows.first?.number == "1")
    #expect(isSmooth(seen[4]), "\(seen[4].responseMilliseconds)")
  }

  @Test func searching100MBDoesNotFreezeTheWindow() throws {
    let file = try skyed.file("big.json", Self.json() + Data("\nThe END é".utf8))
    let seen = try open(
      file,
      [
        .see(.window), .press("cmd+f"), .watchSearch(typing: "the end É"), .press("cmd+a"),
        .watchSearch(typing: "\"id"), .press("escape"), .see(.window),
      ])
    #expect(seen[1].findStatus == "1 of 1")
    #expect(seen[1].selection == "The END é")
    #expect(seen[1].cursorIsVisible)
    #expect(seen[2].findStatus?.hasPrefix("1 of ") == true)
    for each in seen[1...2] {
      #expect(each.responseMilliseconds.count > 20, "It could respond while it was searching")
      // This build isn't optimized. But a window that waits for the search would be stuck for several
      // seconds.
      #expect(each.responseMilliseconds.max()! < 1500)
    }
  }
}
