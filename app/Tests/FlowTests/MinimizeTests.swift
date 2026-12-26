import Driver
import Foundation
import Testing

/// Windows in the Dock. While many tests run at once, one can take over 16 seconds to get there, because
/// they all wait for the same Dock. So these run one after the other, and `make test-app` runs them on
/// their own.
@Suite(.serialized) final class MinimizeTests {
  private let skyed: Skyed
  init() throws { skyed = try Skyed() }
  deinit { skyed.delete() }

  @Test func windowsCanBeMinimizedAndComeBack() throws {
    let file = try skyed.file("notes.txt", Data("text".utf8))
    let seen = try skyed.open(
      [file],
      [
        .see(.window), .press("cmd+m"), .see(.noWindow), .menu("notes.txt"), .see(.window),
        .menu("Zoom"), .see(.window),
      ])
    #expect(seen[2].title == "notes.txt")
    #expect(seen[3].width != seen[2].width)
  }

  @Test func mergingLeavesMinimizedWindowsAlone() throws {
    let files = try ["1.txt", "2.txt", "3.txt"].map { try skyed.file($0, Data($0.utf8)) }
    let seen = try skyed.open(
      files,
      [
        .seeFile("3.txt"), .menu("Move Tab to New Window"), .see(.window), .minimize("2.txt"),
        // Nothing is left to merge, so the item is off.
        .seeFile("3.txt"), .tryMenu("Merge All Windows"), .see(.window),
        .menu("2.txt"), .see(.window),
      ])
    #expect(seen[3].tabs == [])
    #expect(seen[4].tabs == ["1.txt", "2.txt"])
  }

  @Test func aMinimizedWindowIsStillOpen() throws {
    let files = try ["1.txt", "2.txt", "3.txt"].map { try skyed.file($0, Data("text".utf8)) }
    let seen = try skyed.open(
      [files[0]],
      [
        .seeFile("1.txt"), .press("cmd+o"), .choose(path: files[1].path), .seeFile("2.txt"),
        .moveTabOut, .minimize("1.txt"), .front("2.txt"), .press("cmd+w"), .see(.noWindow),
        .press("cmd+o"), .choose(path: files[2].path), .seeFile("3.txt"),
      ])
    #expect(seen.last?.windows == 1)
    #expect(seen.last?.tabs == [], "It doesn't open in a window that is minimized")
  }
}
