import AppKit
import SkyedCore

/// Plain text that nothing changes except the person typing.
final class TextView: NSTextView {
  private var lineBreak = "\n"
  /// How many lines there were when the numbers were last drawn completely.
  private var numberedLines = 0

  private static let textFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

  /// With TextKit 1: see docs/decisions/001-stack.md.
  static func make() -> (TextView, LayoutManager) {
    let unlimited = CGFloat.greatestFiniteMagnitude
    let storage = NSTextStorage()
    let layoutManager = LayoutManager()
    // Only lays out what is on screen.
    layoutManager.allowsNonContiguousLayout = true
    layoutManager.backgroundLayoutEnabled = false
    layoutManager.typesetter = Typesetter()
    storage.addLayoutManager(layoutManager)
    let container = NSTextContainer(size: NSSize(width: 0, height: unlimited))
    container.widthTracksTextView = true
    layoutManager.addTextContainer(container)

    let view = TextView(frame: .zero, textContainer: container)
    view.isVerticallyResizable = true
    view.autoresizingMask = .width
    view.maxSize = NSSize(width: unlimited, height: unlimited)
    view.isRichText = false
    view.font = textFont
    view.textColor = .textColor
    // In light mode, macOS would leave the colors of the theme on top of the accent color, which can
    // be any. In dark mode it already does this.
    view.selectedTextAttributes[.foregroundColor] = NSColor.textColor
    // Without the background of macOS, which the colors of the theme aren't made for.
    view.markedTextAttributes = [.underlineStyle: NSUnderlineStyle.single.rawValue]
    view.allowsUndo = true

    view.isAutomaticQuoteSubstitutionEnabled = false
    view.isAutomaticDashSubstitutionEnabled = false
    view.isAutomaticTextReplacementEnabled = false
    view.isAutomaticSpellingCorrectionEnabled = false
    view.isAutomaticLinkDetectionEnabled = false
    view.isAutomaticDataDetectionEnabled = false
    view.isAutomaticTextCompletionEnabled = false
    view.isContinuousSpellCheckingEnabled = false
    view.isGrammarCheckingEnabled = false
    view.smartInsertDeleteEnabled = false
    view.inlinePredictionType = .no
    view.mathExpressionCompletionType = .no
    view.writingToolsBehavior = .none
    view.setAccessibilityLabel("Text")
    return (view, layoutManager)
  }

  func load(_ text: String) {
    string = text
    laidOut = 0
    updateLineNumbers()
    checkFonts()
    layOutLongLines()
    setSelectedRange(NSRange(location: 0, length: 0))
    if let end = lines.start(ofLine: 2) {
      let units = textStorage!.mutableString
      let last = units.character(at: end - 1)
      let isCRLF = last == 10 && end > 1 && units.character(at: end - 2) == 13
      lineBreak = isCRLF ? "\r\n" : last == 13 ? "\r" : "\n"
    }
  }

  /// Puts the cursor at the start of this line, or of the closest one there is.
  func go(toLine line: Int) {
    let start = lines.start(ofLine: min(max(line, 1), lines.lineCount))!
    setSelectedRange(NSRange(location: start, length: 0))
    centerSelectionInVisibleArea(nil)
  }

  var lineCount: Int { lines.lineCount }
  var currentLine: Int { lines.line(at: selectedRange().location) }
  private var lines: LineIndex { (layoutManager as! LayoutManager).lines }

  // MARK: Line numbers

  // The text view draws them itself and not in an NSRulerView, so that they always match the text
  // next to them, also while it scrolls.

  private static let digitWidth = ("0" as NSString).size(withAttributes: [.font: textFont]).width

  /// Macs center the text between two equal insets. This moves both to the left of it.
  override var textContainerOrigin: NSPoint {
    NSPoint(x: textContainerInset.width * 2, y: textContainerInset.height)
  }

  private func updateLineNumbers() {
    guard lineCount != numberedLines else { return }
    numberedLines = lineCount
    // Room for three digits or more, and for one on both sides.
    let digits = max(String(lineCount).count, 3) + 2
    let inset = NSSize(width: ceil(CGFloat(digits) * Self.digitWidth) / 2, height: 0)
    if inset != textContainerInset {
      textContainerInset = inset
      laidOut = 0  // The text gets narrower or wider.
    }
    // AppKit only draws the rows again that changed or moved, but the others have new numbers too.
    needsDisplay = true
  }

  override func didChangeText() {
    super.didChangeText()
    updateLineNumbers()
    checkFonts()
    layOutLongLines()
  }

  // MARK: Fonts

  private var isCheckingFonts = false

  /// AppKit looks for characters that the font doesn't have, up to the place that is shown or
  /// selected. In 100 MB that takes a second, so scrolling far would get stuck. This does it
  /// earlier, a few milliseconds at a time.
  ///
  /// AppKit only remembers where the unchecked text starts. An edit moves that back to the cursor,
  /// and checking a part further down would then check everything in between, after every key. So
  /// this waits until nobody types, and starts again. Text that is still checked takes no time.
  /// It waits for scrolling too, because a part takes 40 ms if most of it needs another font.
  private func checkFonts() {
    let layoutManager = layoutManager as! LayoutManager
    guard layoutManager.hasUncheckedFonts, !isCheckingFonts else { return }
    isCheckingFonts = true
    Task { [weak self] in
      var start = 0
      var editCount: Int?
      var visible: NSRect?
      while let self, let storage = textStorage, start < storage.length {
        if editCount != layoutManager.editCount || visible != visibleRect {
          (start, editCount, visible) = (0, layoutManager.editCount, visibleRect)
          try? await Task.sleep(for: .milliseconds(300))
          continue
        }
        let turn = ContinuousClock.now
        while start < storage.length, ContinuousClock.now - turn < .milliseconds(5) {
          // AppKit never checks less than this.
          let end = min(start + (1 << 16), storage.length)
          storage.ensureAttributesAreFixed(in: NSRange(start..<end))
          start = end
        }
        try? await Task.sleep(for: .milliseconds(5))  // Keys and drawing go first.
      }
      layoutManager.hasUncheckedFonts = false
      self?.isCheckingFonts = false
    }
  }

  // MARK: Long lines

  /// Laying out this much takes about 25 ms, so scrolling far within a shorter line is no problem.
  private static let longLine = 250_000
  /// The layout needs about 5 bytes for each UTF-16 unit, here 100 MB. With more text, there isn't
  /// enough memory left for that.
  private static let mostToLayOut = 20_000_000

  private var isLayingOut = false
  /// Long lines are laid out up to here.
  private var laidOut = 0

  /// To show a place far down in a line, AppKit first lays out all of the line before it. In 10 MB
  /// that takes a second. This does it earlier, a few milliseconds at a time, and like `checkFonts`
  /// it waits until nobody types or scrolls.
  private func layOutLongLines() {
    guard !isLayingOut, textStorage!.length > Self.longLine,
      textStorage!.length <= Self.mostToLayOut
    else { return }
    isLayingOut = true
    Task { [weak self] in
      let layoutManager = self?.layoutManager as? LayoutManager
      var left: [Range<Int>] = []
      var editCount: Int?
      var visible: NSRect?
      while let self, let layoutManager {
        if editCount != layoutManager.editCount || visible != visibleRect {
          (editCount, visible) = (layoutManager.editCount, visibleRect)
          try? await Task.sleep(for: .milliseconds(300))
          left = []
          continue
        }
        if left.isEmpty { left = linesToLayOut() }
        guard let line = left.first, let typesetter = layoutManager.typesetter as? Typesetter
        else { break }
        // Asking the layout manager would take longer, because it looks for the start of the line
        // every time.
        let end = typesetter.layOut(line, for: layoutManager, rows: 400)
        laidOut = end
        left[0] = min(end, line.upperBound)..<line.upperBound
        if left[0].isEmpty {
          left.removeFirst()
          sizeToFit()  // The height was only an estimate.
        }
        visible = visibleRect  // That can move the text.
        try? await Task.sleep(for: .milliseconds(1))  // Keys and drawing go first.
      }
      self?.isLayingOut = false
    }
  }

  /// What is missing of every long line. Doesn't look at all lines, because there can be millions.
  private func linesToLayOut() -> [Range<Int>] {
    let layoutManager = layoutManager as! LayoutManager
    let length = textStorage!.length
    guard length <= Self.mostToLayOut else { return [] }
    if length == 0 {
      laidOut = 0
    } else if let edit = layoutManager.firstEdit, edit < laidOut {
      // AppKit keeps the rows before the edit.
      var row = NSRange()
      let glyph = layoutManager.glyphIndexForCharacter(at: min(edit, length - 1))
      layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &row)
      laidOut = layoutManager.characterIndexForGlyph(at: row.location)
    }
    layoutManager.firstEdit = nil
    var ranges: [Range<Int>] = []
    // A line that is longer than one step has at least one of these places in it.
    for place in stride(from: 0, to: length, by: Self.longLine) {
      let line = lines.line(at: place)
      let range = lines.start(ofLine: line)!..<(lines.start(ofLine: line + 1) ?? length)
      if range.count > Self.longLine, range != ranges.last { ranges.append(range) }
    }
    return ranges.filter { $0.upperBound > laidOut }.map {
      max($0.lowerBound, laidOut)..<$0.upperBound
    }
  }

  /// Another width needs other rows.
  override func setFrameSize(_ size: NSSize) {
    let isWidthNew = size.width != frame.width
    super.setFrameSize(size)
    guard isWidthNew else { return }
    laidOut = 0
    layOutLongLines()
  }

  override func drawBackground(in rect: NSRect) {
    super.drawBackground(in: rect)
    guard let layoutManager, let textContainer, let textStorage else { return }
    let origin = textContainerOrigin
    let rows = NSRect(
      x: 0, y: rect.minY - origin.y, width: textContainer.size.width, height: rect.height)
    let glyphs = layoutManager.glyphRange(forBoundingRect: rows, in: textContainer)
    let visible = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    let attributes: [NSAttributedString.Key: Any] = [
      .font: Self.textFont, .foregroundColor: Theme.secondary,
    ]
    for line in lines.line(at: visible.location)...lines.line(at: visible.upperBound) {
      let start = lines.start(ofLine: line)!
      guard start >= visible.location else { continue }  // Only the rest of a long line is visible.
      var top: CGFloat
      if start < textStorage.length {
        let glyph = layoutManager.glyphIndexForCharacter(at: start)
        top = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
        // An emoji makes its row higher. The number goes on the same baseline as the text. Line
        // breaks and tabs aren't drawn, and don't say where that is.
        if !layoutManager.notShownAttribute(forGlyphAt: glyph) {
          top += layoutManager.location(forGlyphAt: glyph).y
          top -= layoutManager.defaultBaselineOffset(for: Self.textFont)
        }
      } else {
        guard layoutManager.extraLineFragmentTextContainer != nil else { continue }
        top = layoutManager.extraLineFragmentRect.minY
      }
      let number = String(line) as NSString
      let right = origin.x - Self.digitWidth
      number.draw(
        at: NSPoint(x: right - number.size(withAttributes: attributes).width, y: top + origin.y),
        withAttributes: attributes)
    }
  }

  // MARK: VoiceOver

  /// AppKit gives VoiceOver the rows on screen as lines. To number them, it lays out all text before
  /// the cursor. That takes about 0.1 s here, but in 100 MB Skyed got stuck. So in longer texts,
  /// VoiceOver gets the lines of the file, with the numbers that are on screen.
  private static let mostToCountRows = 250_000
  /// Nobody listens to more than this at once.
  private static let mostToRead = 10_000

  private var countsRows: Bool { textStorage!.length <= Self.mostToCountRows }

  /// AppKit would look for pictures in all of the text. Right after opening 100 MB that takes a second.
  override func accessibilityChildren() -> [Any]? { [] }

  // For VoiceOver, the first line is 0.

  override func accessibilityInsertionPointLineNumber() -> Int {
    countsRows ? super.accessibilityInsertionPointLineNumber() : currentLine - 1
  }

  override func accessibilityLine(for index: Int) -> Int {
    guard !countsRows else { return super.accessibilityLine(for: index) }
    return lines.line(at: min(max(index, 0), textStorage!.length)) - 1
  }

  override func accessibilityRange(forLine line: Int) -> NSRange {
    guard !countsRows else { return super.accessibilityRange(forLine: line) }
    guard line >= 0, let start = lines.start(ofLine: line + 1) else {
      return NSRange(location: NSNotFound, length: 0)
    }
    let length = textStorage!.length
    let end = lines.start(ofLine: line + 2) ?? length
    guard end - start > Self.mostToRead else { return NSRange(start..<end) }
    let cursor = selectedRange().location
    guard line == currentLine - 1 else {
      return textStorage!.mutableString.rangeOfComposedCharacterSequences(
        for: NSRange(location: start, length: Self.mostToRead))
    }
    // Of a very long line, only the row with the cursor.
    var row = NSRange()
    let glyph = layoutManager!.glyphIndexForCharacter(at: min(cursor, length - 1))
    layoutManager!.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &row)
    return layoutManager!.characterRange(forGlyphRange: row, actualGlyphRange: nil)
  }

  /// One edit with its own undo.
  func replace(_ range: Range<Int>, with text: String) {
    breakUndoCoalescing()
    insertText(text, replacementRange: NSRange(range))
    breakUndoCoalescing()
    // What belongs to the same undo ends with the next event, but a search doesn't end in one. So
    // without this, undo would also take back what is typed next.
    let event = NSEvent.otherEvent(
      with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
      context: nil, subtype: 0, data1: 0, data2: 0)!
    NSApp.postEvent(event, atStart: true)
  }

  /// Return adds the line break that the file uses, taken from its first line. With Option or
  /// Control too, where macOS would add other ones.
  override func insertNewline(_: Any?) { insertText(lineBreak, replacementRange: selectedRange()) }
  override func insertNewlineIgnoringFieldEditor(_ sender: Any?) { insertNewline(sender) }
  override func insertLineBreak(_ sender: Any?) { insertNewline(sender) }

  /// Keeps an accent, or Japanese, that isn't finished yet. It only counts as an edit after this.
  func finishInput() {
    guard hasMarkedText() else { return }
    unmarkText()
    inputContext?.discardMarkedText()  // Or the input method would insert it again.
  }

  /// Refuses NUL, because Skyed would take the saved file for a binary one and not open it again.
  override func shouldChangeText(in range: NSRange, replacementString text: String?) -> Bool {
    if text?.utf16.contains(0) == true {
      NSSound.beep()
      return false
    }
    return super.shouldChangeText(in: range, replacementString: text)
  }
}
