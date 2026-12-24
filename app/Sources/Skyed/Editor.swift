import AppKit
import SkyedCore

/// One file in one window. It doesn't use NSDocument, because that starts macOS's helper processes
/// for the open and save dialogs, about 35 MB, soon after a file opens.
@MainActor final class Editor: NSObject {
  private static var all: [Editor] = []

  private let window: NSWindow
  private let textView = TextView.make()
  private var url: URL
  private var version: FileVersion
  /// Nil if the file is read-only, because saving could damage it.
  private let encoding: TextEncoding?
  /// Once it is, undoing every edit no longer gives the text that is on disk.
  private var wasSaved = false

  /// If the file can be new, it doesn't have to exist. Saving creates it.
  static func open(_ url: URL, atLine line: Int? = nil, canBeNew: Bool = false) throws {
    // Two windows with the same file would overwrite each other's changes.
    var editor = editor(of: url)
    if editor == nil {
      let isNew = try canBeNew && FileVersion(of: url) == .missing
      let new = Editor(try isNew ? TextFile(Data()) : TextFile(contentsOf: url), at: url)
      all.append(new)
      editor = new
    }
    editor?.window.makeKeyAndOrderFront(nil)
    if let line { editor?.textView.go(toLine: line) }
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
    var warning: String?
    switch file.access {
    case .editable(let encoding): self.encoding = encoding
    case .readOnly(let text): (encoding, warning) = (nil, text)
    }
    super.init()

    textView.load(file.text)
    textView.isEditable = encoding != nil
    textView.delegate = self
    let scrollView = NSScrollView()
    scrollView.hasVerticalScroller = true
    scrollView.documentView = textView

    window.contentView = scrollView
    window.initialFirstResponder = textView
    window.delegate = self
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.center()
    showName()
    NotificationCenter.default.addObserver(
      self, selector: #selector(didUndo), name: .NSUndoManagerDidUndoChange,
      object: window.undoManager)
    if let warning {
      window.subtitle = "Read-only"
      show(warning, title: "“\(url.lastPathComponent)” is open read-only.")
    }
  }

  private func showName() {
    window.title = url.lastPathComponent
    window.representedURL = url
  }

  private func show(_ text: String, title: String) {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = text
    alert.beginSheetModal(for: window)
  }

  // MARK: Saving

  @objc func saveFile(_: Any?) {
    if canSave { save(to: url, replacing: version) }
  }

  /// A file that wasn't edited isn't written at all, unless it doesn't exist yet.
  private var canSave: Bool { window.isDocumentEdited || version == .missing }

  @objc func saveFileAs(_: Any?) {
    let panel = NSSavePanel()
    panel.directoryURL = url.deletingLastPathComponent()
    panel.nameFieldStringValue = url.lastPathComponent
    panel.isExtensionHidden = false
    panel.beginSheetModal(for: window) { [self] response in
      guard response == .OK, let new = panel.url else { return }
      if let other = Self.editor(of: new), other !== self {
        return show(
          "It is open in another window. Close that window first, or choose another name.",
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

  private func save(to new: URL, replacing old: FileVersion) {
    guard let encoding else { return }
    do {
      version = try TextFile.save(textView.string, as: encoding, to: new, replacing: old)
    } catch {
      return showSaveError(error, for: new)
    }
    url = new
    showName()
    // Otherwise one undo could take back typing from before and after this save.
    textView.breakUndoCoalescing()
    wasSaved = true
    window.isDocumentEdited = false
  }

  private func showSaveError(_ error: Error, for file: URL) {
    show(error.localizedDescription, title: "“\(file.lastPathComponent)” can’t be saved.")
  }

  @objc private func didUndo(_: Notification) {
    if !wasSaved, window.undoManager?.canUndo == false { window.isDocumentEdited = false }
  }
}

extension Editor: NSTextViewDelegate, NSWindowDelegate, NSMenuItemValidation {
  func textDidChange(_: Notification) { window.isDocumentEdited = true }

  func windowWillClose(_: Notification) { Self.all.removeAll { $0 === self } }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    switch item.action {
    case #selector(saveFile): canSave
    case #selector(saveFileAs): encoding != nil
    default: true
    }
  }
}
