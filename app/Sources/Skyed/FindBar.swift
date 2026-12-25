import AppKit
import SkyedCore

/// Finds and replaces in one text view. The search runs on another thread, so the window never
/// waits for it.
@MainActor final class FindBar: NSObject, NSTextFieldDelegate {
  private let textView: TextView
  private let scrollView: NSScrollView
  private let queryField = NSTextField()
  private let replacementField = NSTextField()
  private let status = NSTextField(labelWithString: "")
  private let matchCase = NSButton()
  private let isRegex = NSButton()

  /// Nil if the text or the query has changed since the last search.
  private var matches: [Range<Int>]?
  /// The search that is running.
  private var search: Task<Void, Never>?

  init(for textView: TextView, in scrollView: NSScrollView) {
    self.textView = textView
    self.scrollView = scrollView
    super.init()
    scrollView.findBarView = makeView()
    // Unlike the text view's delegate, this also hears about accents that aren't finished yet.
    NotificationCenter.default.addObserver(
      self, selector: #selector(didEdit), name: NSTextStorage.didProcessEditingNotification,
      object: textView.textStorage)
  }

  private func makeView() -> NSView {
    for (field, name) in [(queryField, "Find"), (replacementField, "Replace With")] {
      field.placeholderAttributedString = NSAttributedString(
        string: name, attributes: [.foregroundColor: Theme.secondary, .font: field.font!])
      field.setAccessibilityLabel(name)
      field.delegate = self
      field.cell?.isScrollable = true
      // Or the fields and the text would share their undo history. Now it is only the text's.
      field.cell?.allowsUndo = false
    }
    queryField.nextKeyView = replacementField
    replacementField.nextKeyView = queryField
    status.identifier = NSUserInterfaceItemIdentifier("find-status")
    status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    status.textColor = Theme.secondary
    status.lineBreakMode = .byTruncatingTail

    func set(_ button: NSButton, _ title: String, _ name: String, _ action: Selector) {
      button.title = title
      button.setAccessibilityLabel(name)
      button.toolTip = name
      button.bezelStyle = .push
      button.target = self
      button.action = action
    }
    func button(_ title: String, _ name: String, _ action: Selector) -> NSButton {
      let button = NSButton()
      set(button, title, name, action)
      return button
    }
    for toggle in [matchCase, isRegex] { toggle.setButtonType(.pushOnPushOff) }
    set(matchCase, "Aa", "Match Case", #selector(queryChanged))
    set(isRegex, ".*", "Regular Expression", #selector(queryChanged))
    let replaceButtons = [
      button("Replace", "Replace", #selector(replace)),
      button("Replace All", "Replace All", #selector(replaceAll)),
    ]
    for button in replaceButtons { button.isEnabled = textView.isEditable }

    let grid = NSGridView(views: [
      [
        queryField,
        NSStackView(views: [
          matchCase, isRegex, button("‹", "Find Previous", #selector(findPrevious)),
          button("›", "Find Next", #selector(findNext)), button("Done", "Done", #selector(close)),
        ]),
      ],
      [replacementField, NSStackView(views: replaceButtons)],
      [status],
    ])
    grid.rowSpacing = 6
    grid.mergeCells(inHorizontalRange: NSRange(0..<2), verticalRange: NSRange(2..<3))
    for row in 0..<2 {
      grid.cell(atColumnIndex: 0, rowIndex: row).xPlacement = .fill
      grid.row(at: row).rowAlignment = .none
      grid.row(at: row).yPlacement = .center
    }
    grid.cell(atColumnIndex: 0, rowIndex: 2).xPlacement = .fill
    status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    grid.translatesAutoresizingMaskIntoConstraints = false

    let view = NSView()
    view.addSubview(grid)
    NSLayoutConstraint.activate([
      grid.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
      grid.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
      grid.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
      grid.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6),
    ])
    view.frame.size = NSSize(width: scrollView.frame.width, height: view.fittingSize.height)
    return view
  }

  // MARK: Showing

  func show() {
    setVisible(true)
    queryField.selectText(nil)
  }

  @objc func close() {
    stop()
    matches = nil  // There can be millions.
    status.stringValue = ""
    setVisible(false)
    textView.window?.makeFirstResponder(textView)
  }

  /// macOS puts the bar on top of the text. This moves the text down below it, and back.
  private func setVisible(_ visible: Bool) {
    guard visible != scrollView.isFindBarVisible else { return }
    let clipView = scrollView.contentView
    var bounds = clipView.bounds
    bounds.origin.y += clipView.contentInsets.top
    scrollView.isFindBarVisible = visible
    scrollView.tile()
    bounds.origin.y -= clipView.contentInsets.top
    clipView.scroll(to: clipView.constrainBoundsRect(bounds).origin)
    scrollView.reflectScrolledClipView(clipView)
  }

  /// Nothing that is still running changes the window or the text after this.
  func stop() {
    search?.cancel()
    search = nil
  }

  @objc private func didEdit(_ notification: Notification) {
    guard (notification.object as! NSTextStorage).editedMask.contains(.editedCharacters) else {
      return
    }
    status.stringValue = search == nil ? "" : "Stopped"
    matches = nil
    stop()
  }

  func controlTextDidChange(_ notification: Notification) {
    if notification.object as? NSTextField === queryField { queryChanged() }
  }

  func control(_ control: NSControl, textView _: NSTextView, doCommandBy command: Selector) -> Bool
  {
    switch command {
    case #selector(NSResponder.insertNewline):
      if control === queryField { findNext() } else if textView.isEditable { replace() }
    case #selector(NSResponder.cancelOperation): close()
    default: return false
    }
    return true
  }

  // MARK: Finding

  /// Where to look for the match to select.
  private enum Place {
    /// The first one that starts here or later.
    case from(Int)
    case next, previous
  }

  @objc private func queryChanged() {
    // Buttons that aren't pushed would get this color too.
    for toggle in [matchCase, isRegex] {
      toggle.bezelColor = toggle.state == .on ? Theme.pushedButton : nil
    }
    matches = nil
    find(.from(textView.selectedRange().location))
  }

  @objc func findNext() { findAgain(.next) }
  @objc func findPrevious() { findAgain(.previous) }

  private func findAgain(_ place: Place) {
    if queryField.stringValue.isEmpty { return show() }
    setVisible(true)
    find(place)
  }

  private func find(_ place: Place) {
    textView.finishInput()
    if let matches, search == nil { return select(place, in: matches) }
    let cursor = Cursor(textView)
    run {
      try $0.matches(in: $1)
    } then: { [self] in
      matches = $0
      if Cursor(textView) == cursor {
        select(place, in: $0)
      } else {
        status.stringValue = "\($0.count) found"
      }
    }
  }

  /// If someone has moved it during a search, it stays there. Or the next key could replace a match
  /// that has just been selected.
  private struct Cursor: Equatable {
    let selection: NSRange
    let isInText: Bool

    @MainActor init(_ textView: NSTextView) {
      selection = textView.selectedRange()
      isInText = textView.window?.firstResponder === textView
    }
  }

  private func select(_ place: Place, in matches: [Range<Int>]) {
    guard !matches.isEmpty else {
      status.stringValue = queryField.stringValue.isEmpty ? "" : "Not found"
      return
    }
    let selection = Range(textView.selectedRange())!
    var index: Int
    switch place {
    case .from(let position): index = firstIndex(in: matches, from: position)
    case .next:
      index = firstIndex(in: matches, from: selection.lowerBound)
      if index < matches.count, matches[index] == selection { index += 1 }
    case .previous: index = firstIndex(in: matches, from: selection.lowerBound) - 1
    }
    index = (index + matches.count) % matches.count
    let match = NSRange(matches[index])
    textView.setSelectedRange(match)
    textView.scrollRangeToVisible(match)
    status.stringValue = "\(index + 1) of \(matches.count)"
  }

  /// The number of matches if there is none. There can be millions, so it doesn't look at each.
  private func firstIndex(in matches: [Range<Int>], from position: Int) -> Int {
    var (low, high) = (0, matches.count)
    while low < high {
      let middle = (low + high) / 2
      if matches[middle].lowerBound < position { low = middle + 1 } else { high = middle }
    }
    return low
  }

  // MARK: Replacing

  /// Skyed couldn't open a file with a NUL again.
  private var replacement: String { replacementField.stringValue.replacing("\0", with: "") }

  /// Replaces the match that is selected and goes to the next one. If none is, it only does that.
  @objc private func replace() {
    textView.finishInput()
    let cursor = Cursor(textView)
    let selection = Range(cursor.selection)!
    let replacement = replacement
    run {
      try $0.replacement(for: selection, in: $1, with: replacement)
    } then: { [self] new in
      guard Cursor(textView) == cursor else {
        status.stringValue = "Stopped"
        return
      }
      guard let new else { return find(.from(selection.lowerBound)) }
      textView.replace(selection, with: new)
      // An empty match, such as the end of a line, is still there after the new text.
      let end = selection.lowerBound + new.utf16.count
      find(.from(selection.isEmpty ? end + 1 : end))
    }
  }

  @objc private func replaceAll() {
    textView.finishInput()
    let replacement = replacement
    run {
      try $0.replaceAll(in: $1, with: replacement)
    } then: { [self] all in
      if let all { textView.replace(all.range, with: all.text) }
      status.stringValue = all.map { "Replaced \($0.count)" } ?? "Not found"
    }
  }

  // MARK: Searching

  /// Calls `then` with the result, unless an edit or another search comes first.
  private func run<Result: Sendable>(
    _ work: @escaping @Sendable (Search, String) throws -> Result,
    then: @escaping (Result) -> Void
  ) {
    stop()
    do {
      let query = try Search(
        queryField.stringValue, isRegex: isRegex.state == .on, matchesCase: matchCase.state == .on)
      let text = textView.string
      status.stringValue = "Searching…"
      search = Task {
        do {
          let result = try await Self.inBackground { try work(query, text) }
          guard !Task.isCancelled else { return }
          search = nil
          then(result)
        } catch {
          guard !Task.isCancelled else { return }
          search = nil
          status.stringValue = error.localizedDescription
        }
      }
    } catch {
      status.stringValue = error.localizedDescription
    }
  }

  @concurrent private static func inBackground<Result: Sendable>(
    _ work: @Sendable () throws -> Result
  ) async throws -> Result { try work() }
}
