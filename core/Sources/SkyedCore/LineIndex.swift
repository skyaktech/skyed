import Foundation

/// Where every line of a text starts, kept up to date while the text is edited.
///
/// Lines are numbered from 1. Positions count UTF-16 units, as `NSString` and AppKit do. A line
/// ends with `\n`, `\r` or `\r\n`, so the numbers match those in most compilers' messages.
public struct LineIndex: Sendable {
  /// Four bytes per line instead of eight saves 32 MB in a file with 8 million lines. It is enough
  /// for texts of up to 4 billion units.
  private var starts: [UInt32] = [0]

  /// Every start from index `shifted` on is still missing this shift. Without it, a key press at
  /// the top of a long file would change every start. It wraps around for negative shifts.
  private var shift: UInt32 = 0
  private var shifted = 1

  public init(_ text: NSString) {
    // Counts first, because an array that grows to millions of lines takes over twice the memory.
    var count = 1
    forEachLineStart(from: 1, through: text.length, in: text) { _ in count += 1 }
    starts.reserveCapacity(count)
    forEachLineStart(from: 1, through: text.length, in: text) { starts.append(UInt32($0)) }
    shifted = starts.count
  }

  public var lineCount: Int { starts.count }

  /// The line that has this position. A line break belongs to the line it ends.
  public func line(at position: Int) -> Int {
    firstIndex(startingAfter: position)
  }

  /// Nil if there is no such line.
  public func start(ofLine line: Int) -> Int? {
    starts.indices.contains(line - 1) ? start(at: line - 1) : nil
  }

  /// Call this after every edit. The parameters are the ones `NSTextStorage` gives its delegate:
  /// `edited` is the new text's range, and `changeInLength` is how much longer the text became.
  public mutating func update(edited: Range<Int>, changeInLength: Int, in text: NSString) {
    // Whether a line starts at a position depends on the units on both sides of it, so both ends
    // of the edit count too. The first line always starts at 0.
    let first = max(edited.lowerBound, 1)
    let low = firstIndex(startingAfter: first - 1)
    let high = firstIndex(startingAfter: edited.upperBound - changeInLength)
    var new: [UInt32] = []
    forEachLineStart(from: first, through: edited.upperBound, in: text) { new.append(UInt32($0)) }

    moveShift(to: high)
    starts.replaceSubrange(low..<high, with: new)
    shifted = low + new.count
    shift &+= UInt32(truncatingIfNeeded: changeInLength)
  }

  private func start(at index: Int) -> Int {
    Int(index < shifted ? starts[index] : starts[index] &+ shift)
  }

  private func firstIndex(startingAfter position: Int) -> Int {
    var low = 0
    var high = starts.count
    while low < high {
      let middle = (low + high) / 2
      if start(at: middle) > position { high = middle } else { low = middle + 1 }
    }
    return low
  }

  /// Edits are usually close together, so this has few starts to change.
  private mutating func moveShift(to index: Int) {
    if shifted < index {
      for each in shifted..<index { starts[each] &+= shift }
    } else {
      for each in index..<shifted { starts[each] &-= shift }
    }
    shifted = index
  }
}

/// Finds the positions in this range where a line starts. Reads the text in parts, because asking
/// `NSString` for one unit at a time is slow.
private func forEachLineStart(
  from first: Int, through last: Int, in text: NSString, do body: (Int) -> Void
) {
  guard first <= last else { return }
  let newline = unichar(0x0A)
  let carriageReturn = unichar(0x0D)
  var units = [unichar](repeating: 0, count: min(last - first + 1, 1 << 16))
  var previous = text.character(at: first - 1)
  var position = first
  let end = min(last + 1, text.length)
  while position < end {
    let count = min(units.count, end - position)
    text.getCharacters(&units, range: NSRange(location: position, length: count))
    for unit in units[..<count] {
      if previous == newline || previous == carriageReturn && unit != newline {
        body(position)
      }
      previous = unit
      position += 1
    }
  }
  // Nothing follows the end of the text, so a \r there can't be half of a \r\n.
  if last == text.length, previous == newline || previous == carriageReturn {
    body(last)
  }
}
