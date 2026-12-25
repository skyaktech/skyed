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
    return (view, layoutManager)
  }

  func load(_ text: String) {
    string = text
    updateLineNumbers()
    checkFonts()
    setSelectedRange(NSRange(location: 0, length: 0))
    let bytes = text.utf8
    if let first = bytes.firstIndex(where: { $0 == 10 || $0 == 13 }) {
      let isCR = bytes[first] == 13
      lineBreak = isCR ? (bytes[first...].dropFirst().first == 10 ? "\r\n" : "\r") : "\n"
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
    if inset != textContainerInset { textContainerInset = inset }
    // AppKit only draws the rows again that changed or moved, but the others have new numbers too.
    needsDisplay = true
  }

  override func didChangeText() {
    super.didChangeText()
    updateLineNumbers()
    checkFonts()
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
