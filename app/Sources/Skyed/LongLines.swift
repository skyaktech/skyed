import AppKit
import CutText

/// Lays out long lines in parts. AppKit asks for the rows that are on screen, but its typesetter
/// only stops at the end of a line. In 10 MB on one line, that took a second for every key.
///
/// See docs/decisions/004-long-lines.md.
final class Typesetter: NSATSTypesetter {
  /// More than fits in one row, in UTF-16 units. AppKit asks again until it has all the rows it needs.
  private static let partLength = 4000

  /// The text, with a line break where the part that is laid out ends.
  private var cutText: CutText?
  /// The last row of the part, if it ends at the cut. With the text after the cut, it can get longer,
  /// or shorter if its last word no longer fits.
  private var unfinishedRow: Range<Int>?

  /// How far AppKit's last request got, and how many rows it had.
  private var last = (end: 0, rows: 0)

  override func layoutCharacters(
    in range: NSRange, for layoutManager: NSLayoutManager, maximumNumberOfLineFragments rows: Int
  ) -> NSRange {
    guard range.length > Self.partLength, let layoutManager = layoutManager as? LayoutManager else {
      return super.layoutCharacters(
        in: range, for: layoutManager, maximumNumberOfLineFragments: rows)
    }
    // On its way to the end of the text, AppKit asks for 100 rows at a time, and looks for the start
    // of the line every time. With more and more rows, 10 MB take one second instead of 2.5.
    let isNext = range.location == last.end
    let rows = isNext ? max(rows, min(last.rows * 2, 100_000)) : rows
    let end = layOut(Range(range)!, for: layoutManager, rows: rows)
    last = (end, rows)
    return NSRange(range.location..<end)
  }

  /// Returns where the last of these rows ends. There can be more than `rows`, but not many.
  func layOut(_ range: Range<Int>, for layoutManager: LayoutManager, rows: Int) -> Int {
    let text = layoutManager.textStorage!
    let cutText = CutText(text: text)
    func layOut(from start: Int, to cut: Int?, rows: Int) -> Int {
      cutText.cut = cut ?? NSNotFound
      self.cutText = cutText
      layoutManager.cutText = cutText
      let done = super.layoutCharacters(
        in: NSRange(start..<range.upperBound), for: layoutManager,
        maximumNumberOfLineFragments: rows)
      layoutManager.cutText = nil
      self.cutText = nil
      return done.upperBound
    }
    unfinishedRow = nil
    let end = layOut(from: range.lowerBound, to: cut(after: range.lowerBound, in: text), rows: rows)
    guard let row = unfinishedRow else { return end }
    // AppKit takes everything up to the cut for finished, so this has to replace all of it.
    return layOut(from: row.lowerBound, to: endOfRow(after: row, in: text), rows: 1)
  }

  /// Lays out one line, or the next part of it.
  override func layoutParagraph(at origin: UnsafeMutablePointer<NSPoint>) -> Int {
    guard let cutText, let layoutManager = layoutManager as? LayoutManager else {
      return super.layoutParagraph(at: origin)
    }
    // AppKit has found the end of the line. Everything after that needs the real text.
    layoutManager.cutText = nil
    let glyphs = paragraphGlyphRange
    let isCut = paragraphSeparatorCharacterRange.location == cutText.cut
    if isCut {
      // The character at the cut isn't really a line break.
      setParagraphGlyphRange(
        glyphs, separatorGlyphRange: NSRange(location: glyphs.upperBound, length: 0))
    }
    let start = layoutManager.characterIndexForGlyph(at: glyphs.location)
    let line = layoutManager.lines.start(ofLine: layoutManager.lines.line(at: start))!
    if isCut || start > line {
      // Without this, a part that starts with Hebrew would go from right to left in a line that goes
      // from left to right.
      cutText.paragraphStyle = Self.style(
        currentParagraphStyle, Self.direction(ofLineAt: line, in: layoutManager.textStorage!))
    }
    var end = super.layoutParagraph(at: origin)
    cutText.paragraphStyle = nil
    unfinishedRow = nil
    if isCut {
      // The next part starts with the last row of this one, and replaces it.
      var row = NSRange()
      let rect = layoutManager.lineFragmentRect(
        forGlyphAt: end - 1, effectiveRange: &row, withoutAdditionalLayout: true)
      if row.location > glyphs.location {
        end = row.location
        origin.pointee.y = rect.minY
        unfinishedRow = layoutManager.characterIndexForGlyph(at: end)..<cutText.cut
      }
    }
    cutText.cut =
      cut(after: layoutManager.characterIndexForGlyph(at: end), in: layoutManager.textStorage!)
      ?? NSNotFound
    layoutManager.cutText = cutText
    return end
  }

  private static func style(
    _ style: NSParagraphStyle?, _ direction: NSWritingDirection
  ) -> NSParagraphStyle {
    let style = (style ?? .default).mutableCopy() as! NSMutableParagraphStyle
    style.baseWritingDirection = direction
    style.alignment = .left
    return style
  }

  private static let letterWithDirection = try! NSRegularExpression(
    pattern: "[\\p{Bidi_Class=L}\\p{Bidi_Class=R}\\p{Bidi_Class=AL}]")
  private static let letterFromRightToLeft = try! NSRegularExpression(
    pattern: "[\\p{Bidi_Class=R}\\p{Bidi_Class=AL}]")

  /// The first letter decides, as in AppKit. Only looks at the first part of the line.
  private static func direction(ofLineAt start: Int, in text: NSTextStorage) -> NSWritingDirection {
    let length = min(partLength, text.length - start)
    let part = text.mutableString.substring(with: NSRange(location: start, length: length))
    let all = NSRange(location: 0, length: length)
    let first = letterWithDirection.rangeOfFirstMatch(in: part, range: all)
    guard first.location != NSNotFound else { return .leftToRight }
    let isRightToLeft = letterFromRightToLeft.firstMatch(in: part, range: first) != nil
    return isRightToLeft ? .rightToLeft : .leftToRight
  }

  /// Nil if the text or the line ends there anyway.
  private func cut(after start: Int, in text: NSTextStorage) -> Int? {
    let string = text.mutableString
    let end = start + Self.partLength
    guard end < string.length else { return nil }
    // Not inside an emoji or a \r\n.
    let character = string.rangeOfComposedCharacterSequence(at: end)
    let cut = character.location > start ? character.location : character.upperBound
    // After a \r, the cut would look like the second half of a \r\n.
    guard cut < string.length, ![10, 13].contains(string.character(at: cut)),
      string.character(at: cut - 1) != 13
    else { return nil }
    return cut
  }

  /// Where the first row ends that has all of `unfinished` before its end. Nil if the line ends there.
  ///
  /// Lays out a copy of the next few rows, because the typesetter can't be asked for single ones.
  private func endOfRow(after unfinished: Range<Int>, in text: NSTextStorage) -> Int? {
    let start = unfinished.lowerBound
    let end = cut(after: start, in: text) ?? min(start + Self.partLength, text.length)
    let copy = NSTextStorage(
      attributedString: text.attributedSubstring(from: NSRange(start..<end)))
    let index = self.layoutManager as! LayoutManager
    let line = index.lines.start(ofLine: index.lines.line(at: start))!
    let style = copy.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
    copy.addAttribute(
      .paragraphStyle, value: Self.style(style, Self.direction(ofLineAt: line, in: text)),
      range: NSRange(location: 0, length: copy.length))
    let layoutManager = NSLayoutManager()
    let container = self.layoutManager!.textContainers[0]
    let sameContainer = NSTextContainer(size: container.size)
    sameContainer.lineFragmentPadding = container.lineFragmentPadding
    layoutManager.addTextContainer(sameContainer)
    copy.addLayoutManager(layoutManager)
    var row = 0..<0
    while row.upperBound < unfinished.count {
      var glyphs = NSRange()
      let next = layoutManager.glyphIndexForCharacter(at: row.upperBound)
      layoutManager.lineFragmentRect(forGlyphAt: next, effectiveRange: &glyphs)
      row = Range(layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil))!
    }
    let isLastRow =
      start + row.upperBound == text.length
      || [10, 13].contains(copy.mutableString.character(at: row.upperBound - 1))
    return isLastRow ? nil : start + row.upperBound
  }
}
