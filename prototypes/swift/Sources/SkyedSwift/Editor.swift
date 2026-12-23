import AppKit

/// One file in one window. It doesn't use NSDocument, because that starts macOS's helper processes
/// for the open and save dialogs, about 35 MB, soon after a file opens.
@MainActor final class Editor: NSObject, NSWindowDelegate, NSTextViewDelegate {
  static var all: [Editor] = []

  let window: NSWindow
  private let url: URL
  private let textView: NSTextView
  private var highlighter: Highlighter?

  static func open(_ url: URL) throws {
    // One window per file, and saving through a symlink keeps the symlink.
    let url = url.resolvingSymlinksInPath()
    if let open = all.first(where: { $0.url == url }) {
      open.window.makeKeyAndOrderFront(nil)
      return
    }
    let editor = try Editor(url)
    all.append(editor)
    editor.window.makeKeyAndOrderFront(nil)
    FirstText.report(when: editor.textView)
  }

  private init(_ url: URL) throws {
    let scrollView = makeTextView()
    textView = scrollView.documentView as! NSTextView
    self.url = url
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered, defer: false)
    super.init()
    let bytes = try loadText(from: url, into: textView)

    window.title = url.lastPathComponent
    window.representedURL = url
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.contentView = scrollView
    window.initialFirstResponder = textView
    window.delegate = self
    window.center()
    textView.delegate = self
    textView.setSelectedRange(NSRange(location: 0, length: 0))
    highlighter = Highlighter(textView, extension: url.pathExtension, bytes: bytes)
  }

  func textDidChange(_: Notification) { window.isDocumentEdited = true }

  // MARK: Saving

  @objc func saveFile(_: Any?) { save() }

  @discardableResult private func save() -> Bool {
    // A file that wasn't edited isn't written at all.
    guard window.isDocumentEdited else { return true }
    do {
      try write(textView.string, to: url)
    } catch {
      NSAlert(error: error).runModal()
      return false
    }
    window.isDocumentEdited = false
    return true
  }

  // MARK: Closing

  func windowShouldClose(_: NSWindow) -> Bool {
    guard window.isDocumentEdited else { return true }
    let alert = NSAlert()
    alert.messageText = "Save the changes to “\(window.title)”?"
    for title in ["Save", "Cancel", "Don’t Save"] { alert.addButton(withTitle: title) }
    switch alert.runModal() {
    case .alertFirstButtonReturn: return save()
    case .alertThirdButtonReturn: return true
    default: return false
    }
  }

  func windowWillClose(_: Notification) { Self.all.removeAll { $0 === self } }
}

/// `defaults write tech.skyak.skyed.prototype-swift textkit 2` switches to TextKit 2.
@MainActor private func makeTextView() -> NSScrollView {
  let scrollView = NSScrollView()
  scrollView.hasVerticalScroller = true
  let textKit2 = UserDefaults.standard.integer(forKey: "textkit") == 2
  let textView = NSTextView(usingTextLayoutManager: textKit2)
  if !textKit2, let layoutManager = textView.layoutManager {
    // Lay out only what is on screen.
    layoutManager.allowsNonContiguousLayout = true
    layoutManager.backgroundLayoutEnabled = false
  }
  textView.isRichText = false
  textView.allowsUndo = true
  textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
  textView.textColor = .textColor
  textView.isVerticallyResizable = true
  textView.autoresizingMask = .width
  textView.maxSize = NSSize(
    width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
  textView.textContainer?.widthTracksTextView = true
  // The default is 10 million points, and text further down isn't drawn.
  textView.textContainer?.size.height = .greatestFiniteMagnitude
  // Nothing may change the text except the person typing.
  textView.isAutomaticQuoteSubstitutionEnabled = false
  textView.isAutomaticDashSubstitutionEnabled = false
  textView.isAutomaticTextReplacementEnabled = false
  textView.isAutomaticSpellingCorrectionEnabled = false
  textView.isAutomaticLinkDetectionEnabled = false
  textView.isAutomaticDataDetectionEnabled = false
  textView.isAutomaticTextCompletionEnabled = false
  textView.isContinuousSpellCheckingEnabled = false
  textView.isGrammarCheckingEnabled = false
  textView.smartInsertDeleteEnabled = false
  textView.inlinePredictionType = .no
  textView.writingToolsBehavior = .none
  scrollView.documentView = textView
  return scrollView
}
