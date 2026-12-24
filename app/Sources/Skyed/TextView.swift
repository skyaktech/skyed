import AppKit
import SkyedCore

/// Plain text that nothing changes except the person typing.
final class TextView: NSTextView {
  private var lineBreak = "\n"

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
    view.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
    view.textColor = .textColor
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
    setSelectedRange(NSRange(location: 0, length: 0))
    let bytes = text.utf8
    if let first = bytes.firstIndex(where: { $0 == 10 || $0 == 13 }) {
      let isCR = bytes[first] == 13
      lineBreak = isCR ? (bytes[first...].dropFirst().first == 10 ? "\r\n" : "\r") : "\n"
    }
  }

  /// Puts the cursor at the start of this line, or of the closest one there is.
  func go(toLine line: Int) {
    let lines = LineIndex(string as NSString)
    let start = lines.start(ofLine: min(max(line, 1), lines.lineCount))!
    setSelectedRange(NSRange(location: start, length: 0))
    centerSelectionInVisibleArea(nil)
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
