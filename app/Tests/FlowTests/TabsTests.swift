import Driver
import Foundation
import Testing

/// Files open as tabs of one window, and each tab is as separate as a window.
@Suite final class TabsTests {
  private let skyed: Skyed
  init() throws { skyed = try Skyed() }
  deinit { skyed.delete() }

  private func text(_ file: URL) throws -> String { try String(contentsOf: file, encoding: .utf8) }

  private func files(_ names: String...) throws -> [URL] {
    try names.map { try skyed.file($0, Data("text".utf8)) }
  }

  /// Opens the files one after the other, so that the order of the tabs is known.
  private func open(_ files: [URL], _ steps: [Step]) throws -> [Seen] {
    let first: [Step] = [.seeFile(files[0].lastPathComponent)]
    let others = files.dropFirst().flatMap { file -> [Step] in
      [.press("cmd+o"), .choose(path: file.path), .seeFile(file.lastPathComponent)]
    }
    return Array(try skyed.open([files[0]], first + others + steps).dropFirst(files.count))
  }

  // MARK: Flow 9

  @Test func flow9EachTabKeepsItsCursorAndUndoHistory() throws {
    let seen = try open(
      try files("a.txt", "b.txt"),
      [
        // Two edits in b, and the cursor after "bte".
        .type("b"), .press("right"), .press("right"), .see(.window),
        .press("ctrl+tab"), .seeFile("a.txt"),
        // One edit in a, and the cursor at the end.
        .type("a"), .clickText(5), .see(.window),
        .press("ctrl+tab"), .seeFile("b.txt"),
        .type("B"), .see(.window),
        .press("ctrl+tab"), .seeFile("a.txt"),
        .press("cmd+z"), .see(.window), .press("cmd+z"), .see(.window),
        .press("cmd+shift+z"), .see(.window),
        .press("ctrl+tab"), .seeFile("b.txt"),
        .press("cmd+z"), .see(.window), .press("cmd+z"), .see(.window),
      ])
    #expect(seen[0].cursor == 3)
    #expect(seen[1].text == "text")
    #expect(seen[1].cursor == 0)
    #expect(!seen[1].canUndo, "The edit in b isn't in the history of a")
    #expect(seen[2].text == "atext")
    #expect(seen[3].text == "btext")
    #expect(seen[3].cursor == 3)
    #expect(seen[4].text == "bteBxt", "Typing goes to the tab that shows")
    #expect(seen[5].text == "atext")
    #expect(seen[5].cursor == 5)
    #expect(seen[6].text == "text")
    #expect(!seen[6].isEdited)
    #expect(!seen[6].canUndo)
    #expect(seen[7].text == "text", "Another undo doesn't reach the other tab")
    #expect(seen[8].text == "atext", "Redo works after switching")
    #expect(seen[9].text == "bteBxt")
    #expect(seen[9].cursor == 4)
    #expect(seen[10].text == "btext")
    #expect(seen[11].text == "text")
    #expect(!seen[11].canUndo)
  }

  @Test func eachTabKeepsItsPlaceInALongFile() throws {
    let lines = (1...5000).map { "line \($0)\n" }.joined()
    let long = try ["a.txt", "b.txt"].map { try skyed.file($0, Data(lines.utf8)) }
    let seen = try open(
      long,
      [
        .clickText(20_000), .press("right"), .scroll(6000), .see(.window),
        .press("ctrl+tab"), .seeFile("a.txt"), .press("ctrl+tab"), .seeFile("b.txt"),
      ])
    #expect(seen[1].rows.first?.start == 0)
    #expect(seen[2].rows.first == seen[0].rows.first)
    #expect(seen[2].rows.first?.start != 0)
    #expect(seen[2].cursor == 20_001)
  }

  // MARK: Opening

  @Test func filesOpenAsTabsOfOneWindow() throws {
    let files = try files("a.txt", "b.txt", "c.txt")
    let seen = try open(
      files,
      [
        .see(.window), .press("ctrl+tab"), .seeFile("a.txt"),
        // Next to the tab that shows, and an open file only comes to the front.
        .press("cmd+o"), .choose(path: files[1].path), .seeFile("b.txt"),
      ])
    for look in seen {
      #expect(look.windows == 1)
      #expect(look.tabs == ["a.txt", "b.txt", "c.txt"])
    }
  }

  @Test func severalFilesAtOnceAreTabsToo() throws {
    let seen = try skyed.open(try files("a.txt", "b.txt", "c.txt"), [.see(.window)])
    #expect(seen[0].windows == 1)
    #expect(Set(seen[0].tabs) == ["a.txt", "b.txt", "c.txt"])
  }

  /// The warning belongs to its own tab, also if that isn't the one that shows.
  @Test func aReadOnlyFileWarnsInItsTab() throws {
    let latin = try skyed.file("latin.txt", Data([0x63, 0x61, 0x66, 0xE9]))
    let other = try files("a.txt")
    let seen = try skyed.open(
      other,
      [
        .seeFile("a.txt"), .press("cmd+o"), .choose(path: latin.path), .see(.alert),
        .click("OK"), .see(.window), .press("ctrl+tab"), .seeFile("a.txt"), .type("a"),
        .see(.window),
      ])
    #expect(seen[1].alert?.contains("latin.txt") == true)
    #expect(seen[2].subtitle == "Read-only")
    #expect(seen[2].tabs == ["a.txt", "latin.txt"])
    #expect(seen[4].text == "atext")
  }

  // MARK: Switching

  @Test func switchesWithTheKeyboard() throws {
    let seen = try open(
      try files("a.txt", "b.txt", "c.txt"),
      [
        .press("ctrl+tab"), .see(.window), .press("ctrl+tab"), .see(.window),
        .press("ctrl+shift+backtab"), .see(.window),
        .press("ctrl+shift+backtab"), .see(.window),
      ])
    #expect(seen.map(\.title) == ["a.txt", "b.txt", "a.txt", "c.txt"])
  }

  // MARK: Closing

  /// macOS ignores clicks on other tabs then, but opening a file from the terminal shows another one.
  /// The question stays with its own tab.
  @Test func otherTabsWorkWhileOneIsAsking() throws {
    let files = try files("a.txt", "b.txt")
    let seen = try open(
      files,
      [
        .type("b"), .press("cmd+w"), .see(.alert), .front("a.txt"), .type("a"),
        .press("cmd+s"), .see(.alert), .press("ctrl+tab"), .see(.alert), .click("Cancel"),
        .see(.window), .type("B"), .see(.window),
      ])
    #expect(seen.map(\.title) == ["b.txt", "a.txt", "b.txt", "b.txt", "b.txt"])
    #expect(seen[1].text == "atext")
    #expect(!seen[1].isEdited)
    #expect(seen[4].text == "bBtext")
    #expect(try files.map(text) == ["atext", "text"])
  }

  @Test func closesOneTab() throws {
    let files = try files("a.txt", "b.txt", "c.txt")
    let seen = try open(
      files,
      [
        .type("c"), .press("cmd+w"), .see(.alert), .click("Cancel"), .see(.window),
        .press("cmd+w"), .see(.alert), .click("Don’t Save"), .see(.window),
        .press("cmd+w"), .see(.window), .press("cmd+w"), .quit,
      ])
    #expect(seen[0].alert?.contains("c.txt") == true)
    #expect(seen[1].tabs.count == 3)
    #expect(seen[1].text == "ctext")
    #expect(seen[3].tabs == ["a.txt", "b.txt"])
    #expect(seen[4].windows == 1)
    #expect(seen[4].title == (seen[3].title == "a.txt" ? "b.txt" : "a.txt"))
    #expect(try text(files[2]) == "text")
  }

  /// In a window with tabs, macOS lets the red button close only the tab that shows.
  @Test func theRedButtonAsksToo() throws {
    let files = try files("a.txt", "b.txt")
    let seen = try open(
      files,
      [
        .type("b"), .closeWindow, .see(.alert), .click("Cancel"), .see(.window),
        .closeWindow, .see(.alert), .click("Save"), .see(.window), .closeWindow, .quit,
      ])
    #expect(seen[0].alert?.contains("b.txt") == true)
    #expect(seen[1].tabs == ["a.txt", "b.txt"])
    #expect(seen[3].title == "a.txt")
    #expect(try files.map(text) == ["text", "btext"])
  }

  /// Otherwise the question would be behind the tab that shows.
  @Test func aTabThatIsNotShowingComesToTheFrontToAsk() throws {
    let files = try files("a.txt", "b.txt", "c.txt")
    let seen = try open(
      files,
      [
        .type("c"), .press("ctrl+tab"), .seeFile("a.txt"),
        .closeTab("b.txt"), .see(.window),
        .closeTab("c.txt"), .see(.alert), .click("Cancel"), .see(.window),
        .closeTab("c.txt"), .see(.alert), .click("Save"), .see(.window),
      ])
    #expect(seen[1].title == "a.txt", "Without changes, it just closes")
    #expect(seen[1].tabs == ["a.txt", "c.txt"])
    #expect(seen[2].title == "c.txt")
    #expect(seen[2].alert?.contains("c.txt") == true)
    #expect(seen[3].text == "ctext")
    #expect(seen[5].title == "a.txt")
    #expect(try files.map(text) == ["text", "text", "ctext"])
  }

  @Test func quittingAsksForEveryTab() throws {
    let files = try files("a.txt", "b.txt", "c.txt")
    let seen = try open(
      files,
      [
        .type("c"), .press("ctrl+tab"), .seeFile("a.txt"), .type("a"), .press("ctrl+tab"),
        .seeFile("b.txt"), .press("cmd+q"), .see(.alert), .click("Save"), .see(.alert),
        .click("Save"), .quit,
      ])
    #expect(Set(seen[2...3].map(\.title)) == ["a.txt", "c.txt"], "Each tab shows while it asks")
    #expect(try files.map(text) == ["atext", "text", "ctext"])
  }

  // MARK: Several windows

  @Test func aTabCanMoveToItsOwnWindow() throws {
    let files = try files("a.txt", "b.txt", "c.txt")
    let new = try skyed.file("new.txt", Data("text".utf8))
    let seen = try open(
      files,
      [
        .type("c"), .press("right"), .moveTabOut, .see(.window),
        .type("C"), .see(.window), .press("cmd+z"), .press("cmd+z"), .see(.window),
        .press("cmd+o"), .choose(path: new.path), .seeFile("new.txt"),
        .front("a.txt"), .see(.window), .press("cmd+q"), .quit,
      ])
    #expect(seen[0].windows == 2)
    #expect(seen[0].title == "c.txt")
    #expect(seen[0].cursor == 2)
    #expect(seen[1].text == "ctCext")
    #expect(seen[2].text == "text")
    #expect(!seen[2].isEdited)
    #expect(seen[3].windows == 2)
    #expect(seen[3].tabs == ["c.txt", "new.txt"], "It opens in the window in front")
    #expect(seen[4].tabs == ["a.txt", "b.txt"])
  }
}
