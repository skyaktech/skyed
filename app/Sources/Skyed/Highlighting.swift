import AppKit
import CutText
import SkyedCore

/// Colors the visible text. The parser runs on another thread, so typing never waits for it.
///
/// The colors belong to the layout and not to the text, so they can't be saved, copied or undone.
@MainActor final class Highlighting: NSObject {
  private let textView: NSTextView
  private let layoutManager: LayoutManager
  private var type: FileType?
  /// Nil if the file has no highlighting, or is above the limit.
  private var highlighter: Highlighter?
  /// What the highlighter doesn't know yet.
  private var edits: [(range: Range<Int>, new: String)] = []
  private var isOutdated = false
  private var isUpdating = false

  init(_ textView: NSTextView, _ layoutManager: LayoutManager, in clipView: NSClipView) {
    self.textView = textView
    self.layoutManager = layoutManager
    super.init()
    layoutManager.didEdit = { [weak self] in self?.didEdit($0, changeInLength: $1) }
    for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
      NotificationCenter.default.addObserver(
        self, selector: #selector(update), name: name, object: clipView)
    }
  }

  /// Call this after loading, saving and undo. If the text was above the limit, it tries again.
  func use(_ new: FileType?) {
    guard new != type || highlighter == nil else { return }
    stop()
    type = new
    // Counting the bytes takes long for a huge text, but there are never fewer than this.
    if let new, layoutManager.length <= Highlighter.limit {
      highlighter = Highlighter(textView.string, type: new)
    }
    update()
  }

  private func stop() {
    guard highlighter != nil else { return }
    highlighter = nil
    edits = []
    isUpdating = false
    color(NSRange(location: 0, length: layoutManager.length), nil)
  }

  private func didEdit(_ range: NSRange, changeInLength delta: Int) {
    guard highlighter != nil else { return }
    let new = (textView.string as NSString).substring(with: range)
    edits.append((range.location..<range.upperBound - delta, new))
    // New text has no color. Until the parser is done, what is typed looks like the text before it,
    // or every key in a comment would flicker.
    if range.location > 0, (1...100).contains(range.length) {
      color(range, layoutManager.color(at: range.location - 1))
    }
    update()
  }

  @objc private func update() {
    isOutdated = true
    guard !isUpdating, let highlighter else { return }
    isUpdating = true
    Task {
      // Another language gets a loop of its own, because this one can be waiting for a long parse.
      while highlighter === self.highlighter, isOutdated {
        isOutdated = false
        // One after the other, because they have to arrive in order.
        let known = edits
        edits = []
        for edit in known { await highlighter.replace(edit.range, with: edit.new) }
        let range = rangeToColor
        let tokens = await highlighter.tokens(in: range)
        // These would be for an older text, or another language.
        guard highlighter === self.highlighter, edits.isEmpty else { continue }
        if let tokens { color(range, tokens) } else { stop() }
      }
      if highlighter === self.highlighter { isUpdating = false }
    }
  }

  /// What is visible, and as much again before and after it, so that scrolling shows colors at once.
  private var rangeToColor: Range<Int> {
    let glyphs = layoutManager.glyphRange(
      forBoundingRect: textView.visibleRect, in: textView.textContainer!)
    let visible = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    let start = max(visible.location - visible.length, 0)
    let end = min(visible.upperBound + visible.length, layoutManager.length)
    return start..<end
  }

  private func color(_ range: Range<Int>, _ tokens: [Highlighter.Token]) {
    var end = range.lowerBound
    for token in tokens {
      color(NSRange(end..<token.range.lowerBound), nil)
      color(NSRange(token.range), token.kind.color)
      end = token.range.upperBound
    }
    color(NSRange(end..<range.upperBound), nil)
  }

  /// Leaves text that already has the color alone, so that it isn't drawn again.
  private func color(_ range: NSRange, _ color: NSColor?) {
    var index = range.location
    while index < range.upperBound {
      var run = NSRange()
      let old = layoutManager.color(at: index, sameUntil: &run, in: range)
      if old != color {
        if let color {
          layoutManager.addTemporaryAttribute(
            .foregroundColor, value: color, forCharacterRange: run)
        } else {
          layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: run)
        }
      }
      index = run.upperBound
    }
  }
}

/// Follows every edit, no matter whether it comes from typing, undo, the clipboard or an input
/// method, and before the new text is drawn.
final class LayoutManager: NSLayoutManager {
  private(set) var lines = LineIndex("")
  /// How many edits there were. For `TextView.checkFonts`, as is the next one.
  private(set) var editCount = 0
  /// Where the first one was. For `TextView.layOutLongLines`, which sets it to nil.
  var firstEdit: Int?
  /// An edit has added a lot of text.
  var hasUncheckedFonts = false
  var didEdit: ((_ range: NSRange, _ changeInLength: Int) -> Void)?

  /// Only while `Typesetter` looks for the end of a line. AppKit looks for it in this text.
  var cutText: CutText?
  override var textStorage: NSTextStorage? {
    get { cutText ?? super.textStorage }
    set { super.textStorage = newValue }
  }

  override func processEditing(
    for storage: NSTextStorage, edited mask: NSTextStorageEditActions, range: NSRange,
    changeInLength delta: Int, invalidatedRange: NSRange
  ) {
    if mask.contains(.editedCharacters) {
      // `string` would copy the whole text for every key press.
      let text = storage.mutableString
      if range.length == text.length {
        lines = LineIndex(text)
      } else {
        lines.update(edited: Range(range)!, changeInLength: delta, in: text)
      }
      editCount += 1
      firstEdit = min(firstEdit ?? range.location, range.location)
      if range.length > 1 << 20 { hasUncheckedFonts = true }
    }
    editedLine = lines.line(at: range.location)
    super.processEditing(
      for: storage, edited: mask, range: range, changeInLength: delta,
      invalidatedRange: invalidatedRange)
    editedLine = nil
    if mask.contains(.editedCharacters) { didEdit?(range, delta) }
  }

  /// Only during `processEditing`.
  private var editedLine: Int?

  /// AppKit calls this for the cursor after every edit. To lay out the row that has changed, it first
  /// looks for the start of the line, which takes 10 ms in 10 MB. The typesetter doesn't need that.
  override func ensureLayout(forBoundingRect bounds: NSRect, in container: NSTextContainer) {
    if let editedLine, let typesetter = typesetter as? Typesetter {
      let row = firstUnlaidCharacterIndex()
      let line = lines.start(ofLine: editedLine)!..<(lines.start(ofLine: editedLine + 1) ?? length)
      if row > line.lowerBound, row < line.upperBound {
        _ = typesetter.layOut(row..<line.upperBound, for: self, rows: 1)
      }
    }
    super.ensureLayout(forBoundingRect: bounds, in: container)
  }

  fileprivate var length: Int { textStorage?.length ?? 0 }

  fileprivate func color(at index: Int) -> NSColor? {
    temporaryAttribute(.foregroundColor, atCharacterIndex: index, effectiveRange: nil) as? NSColor
  }

  fileprivate func color(
    at index: Int, sameUntil run: inout NSRange, in range: NSRange
  ) -> NSColor? {
    temporaryAttribute(
      .foregroundColor, atCharacterIndex: index, longestEffectiveRange: &run, in: range)
      as? NSColor
  }
}
