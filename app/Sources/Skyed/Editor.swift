import AppKit
import SkyedCore

/// One file in one tab. To macOS, every tab is a window, so each has its own cursor and undo history.
/// It doesn't use NSDocument, because that starts macOS's helper processes for the open and save
/// dialogs, about 35 MB, soon after a file opens.
@MainActor final class Editor: NSObject {
  private(set) static var all: [Editor] = []

  private let window: NSWindow
  private let textView: TextView
  private let highlighting: Highlighting
  private let scrollView = NSScrollView()
  private var url: URL
  private var version: FileVersion
  /// Nil if the file is read-only, because saving could damage it.
  private let encoding: TextEncoding?
  /// Why the file is read-only, until that has been shown.
  private var warning: String?
  /// Once it is, undoing every edit no longer gives the text that is on disk.
  private var wasSaved = false
  /// The answer was Don't Save while quitting, and nothing was typed since.
  private var canDiscard = false

  /// If the file can be new, it doesn't have to exist. Saving creates it.
  static func open(_ url: URL, atLine line: Int? = nil, canBeNew: Bool = false) throws {
    // Two windows with the same file would overwrite each other's changes.
    var editor = editor(of: url)
    if editor == nil {
      let isNew = try canBeNew && FileVersion(of: url) == .missing
      let new = Editor(try isNew ? TextFile(Data()) : TextFile(contentsOf: url), at: url)
      front?.window.addTabbedWindow(new.window, ordered: .above)
      all.append(new)
      editor = new
    }
    editor?.show()
    editor?.showWarning()
    if let line { editor?.textView.go(toLine: line) }
  }

  /// The one that gets the next file as a tab next to it. Nil if every window is minimized.
  private static var front: Editor? {
    // Has the tabs behind the one that shows too. Not `isVisible`, because no window is while
    // Skyed is hidden.
    NSApp.orderedWindows.lazy.compactMap { window in
      let shown = window.tabGroup?.selectedWindow ?? window
      return all.first { $0.window === shown }
    }.first { !$0.window.isMiniaturized }
  }

  private static func editor(of url: URL) -> Editor? {
    guard let path = try? TextFile.path(of: url) else { return nil }
    return all.first { (try? TextFile.path(of: $0.url)) == path }
  }

  private init(_ file: TextFile, at url: URL) {
    self.url = url
    version = file.version
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
      defer: false)
    switch file.access {
    case .editable(let encoding): self.encoding = encoding
    case .readOnly(let text): (encoding, warning) = (nil, text)
    }
    let layoutManager: LayoutManager
    (textView, layoutManager) = TextView.make()
    highlighting = Highlighting(textView, layoutManager, in: scrollView.contentView)
    super.init()

    textView.load(file.text)
    textView.isEditable = encoding != nil
    textView.delegate = self
    scrollView.hasVerticalScroller = true
    scrollView.documentView = textView

    window.contentView = scrollView
    window.contentMinSize = NSSize(width: 300, height: 100)
    window.initialFirstResponder = textView
    window.delegate = self
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.tabbingIdentifier = "editor"
    window.center()
    showName()
    NotificationCenter.default.addObserver(
      self, selector: #selector(didUndo), name: .NSUndoManagerDidUndoChange,
      object: window.undoManager)
    if warning != nil { window.subtitle = "Read-only" }
  }

  private func showWarning() {
    guard let warning else { return }
    show(warning, title: "“\(url.lastPathComponent)” is open read-only.")
    self.warning = nil
  }

  private func showName() {
    window.title = url.lastPathComponent
    window.representedURL = url
    updateHighlighting()
  }

  private func updateHighlighting() {
    highlighting.use(FileType(fileExtension: url.pathExtension))
  }

  private func show(_ text: String, title: String) {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = text
    alert.beginSheetModal(for: window)
  }

  // MARK: Tabs

  @objc func showNextTab(_: Any?) { showTab(1) }
  @objc func showPreviousTab(_: Any?) { showTab(-1) }

  /// AppKit has actions for this too, but they do nothing while another app is active. So the tests
  /// couldn't use them.
  private func showTab(_ distance: Int) {
    guard let tabs = window.tabbedWindows, let index = tabs.firstIndex(of: window) else { return }
    (tabs[(index + distance + tabs.count) % tabs.count].delegate as? Editor)?.show()
  }

  /// AppKit has an action for this too, with the same problem.
  @objc func mergeWindows(_: Any?) {
    for other in Self.otherWindows(than: window) {
      (window.tabbedWindows?.last ?? window).addTabbedWindow(other, ordered: .above)
    }
    show()
  }

  /// Without the tabs of this one. One that is minimized or asking something stays as it is.
  private static func otherWindows(than window: NSWindow) -> [NSWindow] {
    all.map(\.window).filter {
      // The tabs behind the one that shows don't know that they are minimized.
      let shown = $0.tabGroup?.selectedWindow ?? $0
      return $0 !== window && window.tabbedWindows?.contains($0) != true && !shown.isMiniaturized
        && $0.attachedSheet == nil
    }
  }

  private func show() {
    // The next line alone doesn't switch to a tab that is asking something.
    window.tabGroup?.selectedWindow = window
    window.makeKeyAndOrderFront(nil)
  }

  // MARK: Find

  /// Made when it is first used, so that opening a file doesn't wait for it.
  private lazy var findBar = FindBar(for: textView, in: scrollView)

  @objc func find(_: Any?) { findBar.show() }
  @objc func findNext(_: Any?) { findBar.findNext() }
  @objc func findPrevious(_: Any?) { findBar.findPrevious() }
  @objc func toggleCase(_: Any?) { findBar.toggleCase() }
  @objc func toggleRegex(_: Any?) { findBar.toggleRegex() }
  @objc func replaceAll(_: Any?) {
    // Holding the keys must not replace what has just been replaced.
    if let event = NSApp.currentEvent, event.type == .keyDown, event.isARepeat { return }
    findBar.replaceAll()
  }

  // MARK: Go to line

  private var goButton: NSButton?

  @objc func goToLine(_: Any?) {
    textView.finishInput()
    let alert = NSAlert()
    alert.messageText = "Go to Line"
    alert.informativeText = "Enter a number from 1 to \(textView.lineCount)."
    let field = NSTextField(string: String(textView.currentLine))
    field.frame.size.width = 200
    field.delegate = self
    field.setAccessibilityLabel("Line number")
    alert.accessoryView = field
    goButton = alert.addButton(withTitle: "Go")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = field
    alert.beginSheetModal(for: window) { [self] response in
      goButton = nil
      guard response == .alertFirstButtonReturn, let line = Self.line(in: field) else { return }
      textView.go(toLine: line)
    }
  }

  private static func line(in field: NSTextField) -> Int? {
    Int(field.stringValue.trimmingCharacters(in: .whitespaces))
  }

  // MARK: Closing

  static func hasUnsavedChanges() -> Bool {
    for editor in all {
      editor.textView.finishInput()
      editor.canDiscard = false
    }
    return all.contains(where: \.isEdited)
  }

  private var isEdited: Bool { window.isDocumentEdited }

  /// Asks about every window with unsaved changes, one after the other. Calls `done` with false as
  /// soon as one has to stay open. It closes none of them, so that cancelling keeps them all.
  static func askToCloseAll(_ done: @escaping (Bool) -> Void) {
    // The other windows still work while one asks, so this looks at all of them every time.
    for editor in all { editor.textView.finishInput() }
    guard let next = all.first(where: { $0.isEdited && !$0.canDiscard }) else { return done(true) }
    next.show()
    // It is already asking or showing something else.
    guard next.window.attachedSheet == nil else { return done(false) }
    next.askToClose { canClose in
      guard canClose else { return done(false) }
      next.canDiscard = true
      askToCloseAll(done)
    }
  }

  /// Calls `done` with true once the changes are saved, or if they don't have to be.
  private func askToClose(_ done: @escaping (Bool) -> Void) {
    let alert = NSAlert()
    alert.messageText = "Do you want to save the changes to “\(url.lastPathComponent)”?"
    alert.informativeText = "If you don’t save them, they are lost."
    alert.addButton(withTitle: "Save")
    let discard = alert.addButton(withTitle: "Don’t Save")
    discard.hasDestructiveAction = true
    (discard.keyEquivalent, discard.keyEquivalentModifierMask) = ("d", .command)
    alert.addButton(withTitle: "Cancel")
    alert.beginSheetModal(for: window) { [self] response in
      switch response {
      case .alertFirstButtonReturn: save(to: url, replacing: version, done)
      case .alertSecondButtonReturn: done(true)
      default: done(false)
      }
    }
  }

  // MARK: Saving

  @objc func saveFile(_: Any?) {
    if canSave { save(to: url, replacing: version) }
  }

  /// A file that wasn't edited isn't written at all, unless it doesn't exist yet.
  private var canSave: Bool { isEdited || version == .missing }

  @objc func saveFileAs(_: Any?) {
    let panel = NSSavePanel()
    panel.directoryURL = url.deletingLastPathComponent()
    panel.nameFieldStringValue = url.lastPathComponent
    panel.isExtensionHidden = false
    panel.beginSheetModal(for: window) { [self] response in
      guard response == .OK, let new = panel.url else { return }
      if let other = Self.editor(of: new), other !== self {
        return show(
          "It is already open in Skyed. Close it first, or choose another name.",
          title: "“\(new.lastPathComponent)” can’t be replaced.")
      }
      // The dialog has asked whether to replace the file, if there is one.
      do {
        save(to: new, replacing: try FileVersion(of: new))
      } catch {
        showSaveError(error, for: new)
      }
    }
  }

  /// Calls `done` with whether the text was saved.
  private func save(
    to new: URL, replacing old: FileVersion, _ done: @escaping (Bool) -> Void = { _ in }
  ) {
    guard let encoding else { return done(false) }
    textView.finishInput()
    do {
      version = try TextFile.save(textView.string, as: encoding, to: new, replacing: old)
    } catch .changedOnDisk {
      return askToOverwrite(new, done)
    } catch {
      showSaveError(error, for: new)
      return done(false)
    }
    url = new
    showName()
    // Otherwise one undo could take back typing from before and after this save.
    textView.breakUndoCoalescing()
    wasSaved = true
    window.isDocumentEdited = false
    done(true)
  }

  private func askToOverwrite(_ file: URL, _ done: @escaping (Bool) -> Void) {
    let current: FileVersion
    do {
      // From before asking, so that another change while asking isn't overwritten either.
      current = try FileVersion(of: file)
    } catch {
      showSaveError(error, for: file)
      return done(false)
    }
    let alert = NSAlert()
    let name = "“\(file.lastPathComponent)”"
    if current == .missing {
      alert.messageText = "Another app moved or deleted \(name)."
      alert.informativeText = "Saving creates it again, with the text in this window."
    } else {
      alert.messageText = "Another app changed \(name)."
      alert.informativeText = "Saving replaces those changes with the text in this window."
    }
    // The first button gets Return, unless it is Cancel. So Return doesn't overwrite anything.
    alert.addButton(withTitle: "Cancel")
    let overwrite = alert.addButton(withTitle: "Save Anyway")
    overwrite.hasDestructiveAction = true
    // Not Cmd+S, because pressing that twice must not overwrite anything.
    (overwrite.keyEquivalent, overwrite.keyEquivalentModifierMask) = ("s", [.command, .option])
    overwrite.toolTip = "Option-Command-S"
    alert.beginSheetModal(for: window) { [self] response in
      guard response == .alertSecondButtonReturn else { return done(false) }
      save(to: file, replacing: current, done)
    }
  }

  private func showSaveError(_ error: Error, for file: URL) {
    show(error.localizedDescription, title: "“\(file.lastPathComponent)” can’t be saved.")
  }

  @objc private func didUndo(_: Notification) {
    updateHighlighting()  // The text can be below the limit again.
    if !wasSaved, window.undoManager?.canUndo == false { window.isDocumentEdited = false }
  }
}

extension Editor: NSTextViewDelegate, NSTextFieldDelegate, NSWindowDelegate, NSMenuItemValidation {
  func controlTextDidChange(_ notification: Notification) {
    goButton?.isEnabled = Self.line(in: notification.object as! NSTextField) != nil
  }

  func textDidChange(_: Notification) {
    window.isDocumentEdited = true
    canDiscard = false
  }

  func windowShouldClose(_: NSWindow) -> Bool {
    textView.finishInput()
    guard isEdited else { return true }
    show()  // The button in a tab closes it while another one shows.
    askToClose { [self] canClose in if canClose { window.close() } }
    return false
  }

  func windowWillClose(_: Notification) {
    if scrollView.findBarView != nil { findBar.stop() }
    Self.all.removeAll { $0 === self }
  }

  private func validateFindItem(_ item: NSMenuItem) -> Bool {
    // Asking `findBar` would make it.
    let isShown = scrollView.isFindBarVisible
    if item.action == #selector(replaceAll) {
      // Someone who presses Cmd+Return in the text expects something else.
      return isShown && findBar.hasFocus && textView.isEditable && window.attachedSheet == nil
    }
    let isOn =
      isShown && (item.action == #selector(toggleCase) ? findBar.matchesCase : findBar.usesRegex)
    item.state = isOn ? .on : .off
    return isShown && window.attachedSheet == nil
  }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    switch item.action {
    case #selector(saveFile): canSave
    case #selector(saveFileAs): encoding != nil
    case #selector(goToLine), #selector(find), #selector(findNext), #selector(findPrevious):
      window.attachedSheet == nil
    case #selector(toggleCase), #selector(toggleRegex), #selector(replaceAll):
      validateFindItem(item)
    case #selector(showNextTab), #selector(showPreviousTab): window.tabbedWindows != nil
    case #selector(mergeWindows): !Self.otherWindows(than: window).isEmpty
    default: true
    }
  }
}
