import AppKit

/// Uses Skyed like a person would, from inside the app, because sending keys from outside needs the
/// Accessibility permission. Runs the steps in the file `SKYED_DRIVER_STEPS` names and writes what
/// it saw to `SKYED_DRIVER_SEEN`.
@_cdecl("skyed_start_driver")
public func start() {
  let environment = ProcessInfo.processInfo.environment
  guard let steps = environment["SKYED_DRIVER_STEPS"], let seen = environment["SKYED_DRIVER_SEEN"]
  else { return }
  // Cutting and pasting must leave the clipboard of whoever runs the tests alone.
  method_exchangeImplementations(
    class_getClassMethod(NSPasteboard.self, #selector(getter: NSPasteboard.general))!,
    class_getClassMethod(NSPasteboard.self, #selector(getter: NSPasteboard.forTests))!)
  // Skyed runs in the background, so that the tests don't take the focus. It has to believe that its
  // front window has it, because AppKit drops keys otherwise.
  let front = #selector(getter: NSApplication.frontWindow)
  replace(#selector(getter: NSApplication.keyWindow), of: NSApplication.self, with: front)
  replace(#selector(getter: NSApplication.mainWindow), of: NSApplication.self, with: front)
  replace(
    #selector(getter: NSApplication.isActive), of: NSApplication.self,
    with: #selector(getter: NSApplication.alwaysActive))
  replace(
    #selector(getter: NSWindow.isKeyWindow), of: NSWindow.self,
    with: #selector(getter: NSWindow.isFrontWindow))
  MainActor.assumeIsolated { Dialog.install() }
  Thread.detachNewThread {
    var output = Output()
    // After every step, because the last one can quit Skyed.
    func write() throws {
      try JSONEncoder().encode(output).write(to: URL(filePath: seen), options: .atomic)
    }
    do {
      for step in try JSONDecoder().decode(
        [Step].self, from: Data(contentsOf: URL(filePath: steps)))
      {
        if let seen = try run(step) { output.seen.append(seen) }
        try write()
      }
    } catch {
      output.error = "\(error)"
      try? write()
    }
    // Not through Skyed, so that a test that wants to quit has to press the keys.
    exit(0)
  }
}

private func replace(_ old: Selector, of type: AnyClass, with new: Selector) {
  method_setImplementation(
    class_getInstanceMethod(type, old)!, class_getMethodImplementation(type, new)!)
}

extension NSApplication {
  @objc fileprivate var alwaysActive: Bool { true }
  @objc fileprivate var frontWindow: NSWindow? {
    let front = orderedWindows.first { $0.isVisible }
    return front?.attachedSheet ?? front
  }
}

extension NSWindow {
  @objc fileprivate var isFrontWindow: Bool { NSApp.frontWindow === self }
}

extension NSPasteboard {
  @objc fileprivate class var forTests: NSPasteboard { testPasteboard }
}
nonisolated(unsafe) private let testPasteboard = NSPasteboard.withUniqueName()

public enum Step: Codable, Sendable {
  case type(String)
  /// A key with modifiers, such as "cmd+shift+s", "delete", "return" or "left".
  case press(String)
  /// Waits until Skyed shows this, then notes everything it shows.
  case see(Expected)
  /// Waits until the frontmost window has this title, then notes everything it shows.
  case seeFile(String)
  /// Picks this file in the Open or Save dialog that is showing.
  case choose(path: String)
  /// Closes the Open or Save dialog that is showing.
  case cancel
  /// Puts text on the clipboard that Skyed uses during the tests.
  case copy(String)
  /// Presses a button in the alert that is showing.
  case click(String)
  /// Writes to a file, as another app would.
  case write(String, path: String)

  public enum Expected: String, Codable, Sendable { case window, dialog, alert, noWindow }
}

/// What the frontmost window of Skyed showed.
public struct Seen: Codable, Equatable, Sendable {
  public var title = ""
  public var subtitle = ""
  public var text = ""
  public var isEdited = false
  public var canUndo = false
  public var windows = 0
  /// How many UTF-16 units are before the cursor.
  public var cursor = 0
  public var cursorIsVisible = false
  /// All text in the alert, if there is one.
  public var alert: String?
  /// The folder and name that the Save dialog suggests.
  public var suggestedFile: String?
}

public struct Output: Codable, Sendable {
  public var seen: [Seen] = []
  public var error: String?
}

struct DriverError: Error, CustomStringConvertible { let description: String }

private func run(_ step: Step) throws -> Seen? {
  switch step {
  case .type(let text):
    for character in text { try press(String(character), code: 0, []) }
  case .press(let keys):
    var parts = keys.components(separatedBy: "+")
    let (characters, code) = key(parts.removeLast())
    let modifiers = parts.reduce(into: NSEvent.ModifierFlags()) {
      $0.formUnion(["cmd": .command, "shift": .shift, "alt": .option, "ctrl": .control][$1]!)
    }
    try press(
      modifiers.contains(.shift) ? characters.uppercased() : characters, code: code, modifiers)
  case .see(let expected):
    return try waitFor("\(expected)") { look(for: expected) }
  case .seeFile(let title):
    return try waitFor("the window \(title)") {
      look(for: .window).flatMap { $0.title == title ? $0 : nil }
    }
  case .choose(let path):
    try waitFor("a dialog") { Dialog.answer(URL(filePath: path)) }
    try waitFor("the dialog to close") { Dialog.showing == nil ? true : nil }
  case .cancel:
    try waitFor("a dialog") { Dialog.answer(nil) }
    try waitFor("the dialog to close") { Dialog.showing == nil ? true : nil }
  case .copy(let text):
    try onMain {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    }
  case .click(let title):
    try waitFor("the button \(title)") {
      let button = alert()?.buttons.first { $0.title == title }
      button?.performClick(nil)
      return button.map { _ in true }
    }
  case .write(let text, let path):
    try Data(text.utf8).write(to: URL(filePath: path))
  }
  return nil
}

// MARK: Dialogs

/// The Open and Save dialogs run in another process, which only takes real clicks and keys. So this
/// closes the dialog with Cancel and tells Skyed that the person picked a file.
@MainActor private enum Dialog {
  static var answer: URL?

  static var showing: NSSavePanel? {
    NSApp.windows.lazy.compactMap { $0 as? NSSavePanel }.first { $0.isVisible }
  }

  static func answer(_ file: URL?) -> Bool? {
    guard let showing else { return nil }
    answer = file
    showing.cancel(nil)
    return true
  }

  static func install() {
    typealias Handler = @convention(block) (NSApplication.ModalResponse) -> Void
    // Open dialogs inherit from Save dialogs, and may or may not have their own version of these.
    replace(#selector(NSSavePanel.begin(completionHandler:))) { selector, old in
      typealias Function = @convention(c) (NSSavePanel, Selector, @escaping Handler) -> Void
      let old = unsafeBitCast(old, to: Function.self)
      let new: @convention(block) (NSSavePanel, @escaping Handler) -> Void = { panel, handler in
        answer = nil
        old(panel, selector) { handler(answer == nil ? $0 : .OK) }
      }
      return new
    }
    replace(#selector(NSSavePanel.beginSheetModal(for:completionHandler:))) { selector, old in
      typealias Function =
        @convention(c) (NSSavePanel, Selector, NSWindow, @escaping Handler) -> Void
      let old = unsafeBitCast(old, to: Function.self)
      let new: @convention(block) (NSSavePanel, NSWindow, @escaping Handler) -> Void = {
        panel, window, handler in
        answer = nil
        old(panel, selector, window) { handler(answer == nil ? $0 : .OK) }
      }
      return new
    }
    replace(#selector(getter: NSSavePanel.url)) { selector, old in
      typealias Function = @convention(c) (NSSavePanel, Selector) -> NSURL?
      let old = unsafeBitCast(old, to: Function.self)
      let new: @convention(block) (NSSavePanel) -> NSURL? = {
        answer as NSURL? ?? old($0, selector)
      }
      return new
    }
    replace(#selector(getter: NSOpenPanel.urls)) { selector, old in
      typealias Function = @convention(c) (NSSavePanel, Selector) -> NSArray
      let old = unsafeBitCast(old, to: Function.self)
      let new: @convention(block) (NSSavePanel) -> NSArray = {
        answer.map { [$0] as NSArray } ?? old($0, selector)
      }
      return new
    }
  }

  private static func replace(_ selector: Selector, _ new: (Selector, IMP) -> Any) {
    var done: Method?
    for dialog in [NSSavePanel.self, NSOpenPanel.self] {
      guard let method = class_getInstanceMethod(dialog, selector), method != done else { continue }
      let block = new(selector, method_getImplementation(method))
      method_setImplementation(method, imp_implementationWithBlock(block))
      done = method
    }
  }
}

// MARK: Keys

private func key(_ name: String) -> (String, UInt16) {
  switch name {
  case "return": ("\r", 36)
  case "delete": ("\u{7F}", 51)
  case "left": ("\u{F702}", 123)
  case "right": ("\u{F703}", 124)
  case "down": ("\u{F701}", 125)
  case "up": ("\u{F700}", 126)
  default: (name, 0)
  }
}

private func press(_ characters: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags) throws {
  try onMain {
    for type in [NSEvent.EventType.keyDown, .keyUp] {
      let event = NSEvent.keyEvent(
        with: type, location: .zero, modifierFlags: modifiers,
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: NSApp.keyWindow?.windowNumber ?? 0, context: nil, characters: characters,
        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
      // NSApplication only passes on keys for the menu while Skyed is in the background.
      if modifiers.contains(.command) {
        NSApp.postEvent(event, atStart: false)
      } else {
        NSApp.keyWindow?.sendEvent(event)
      }
    }
  }
  // The next step has to wait until Skyed has handled the key.
  try waitFor("the key to be handled") {
    NSApp.nextEvent(matching: [.keyDown, .keyUp], until: nil, inMode: .default, dequeue: false)
      == nil ? true : nil
  }
}

// MARK: Looking

@MainActor private func alert() -> (text: String, buttons: [NSButton])? {
  // An alert is a panel with a button that Return presses. So is a dialog, but that is a subclass.
  for window in NSApp.windows where window.isVisible && !(window is NSSavePanel) {
    guard window is NSPanel, let content = window.contentView else { continue }
    let views = content.all
    let buttons = views.compactMap { $0 as? NSButton }.filter { !$0.title.isEmpty }
    guard !buttons.isEmpty else { continue }
    let text = views.compactMap { ($0 as? NSTextField)?.stringValue }.filter { !$0.isEmpty }
    return (text.joined(separator: "\n"), buttons)
  }
  return nil
}

@MainActor private func look(for expected: Step.Expected) -> Seen? {
  let alert = alert()
  let windows = NSApp.orderedWindows.filter { $0.isVisible && !($0 is NSPanel) }
  let dialog = Dialog.showing
  switch expected {
  case .window: guard alert == nil, dialog == nil, !windows.isEmpty else { return nil }
  case .dialog: guard dialog != nil else { return nil }
  case .alert: guard alert != nil else { return nil }
  case .noWindow: guard windows.isEmpty, alert == nil, dialog == nil else { return nil }
  }

  var seen = Seen(windows: windows.count, alert: alert?.text)
  if let dialog, !(dialog is NSOpenPanel), let folder = dialog.directoryURL {
    seen.suggestedFile = folder.appending(path: dialog.nameFieldStringValue).path
  }
  if let window = windows.first {
    seen.title = window.title
    seen.subtitle = window.subtitle
    seen.isEdited = window.isDocumentEdited
    seen.canUndo = window.undoManager?.canUndo ?? false
    if let textView = window.contentView?.all.lazy.compactMap({ $0 as? NSTextView }).first {
      seen.text = textView.string
      seen.cursor = textView.selectedRange().location
      let cursor = textView.firstRect(
        forCharacterRange: NSRange(location: seen.cursor, length: 0), actualRange: nil)
      let visible = window.convertToScreen(textView.convert(textView.visibleRect, to: nil))
      seen.cursorIsVisible = visible.minY <= cursor.minY && cursor.maxY <= visible.maxY
    }
  }
  return seen
}

extension NSView {
  fileprivate var all: [NSView] { [self] + subviews.flatMap(\.all) }
}

// MARK: Threads

private func onMain<T: Sendable>(_ body: @escaping @MainActor () throws -> T) throws -> T {
  nonisolated(unsafe) var result: Result<T, Error>?
  let done = DispatchSemaphore(value: 0)
  DispatchQueue.main.async {
    result = Result(catching: body)
    done.signal()
  }
  guard done.wait(timeout: .now() + 20) == .success else {
    throw DriverError(description: "Skyed is stuck")
  }
  return try result!.get()
}

@discardableResult
private func waitFor<T: Sendable>(
  _ what: String, _ body: @escaping @MainActor () -> T?
) throws -> T {
  let end = Date(timeIntervalSinceNow: 20)
  while Date() < end {
    if let result = try onMain(body) { return result }
    Thread.sleep(forTimeInterval: 0.02)
  }
  let windows = try onMain {
    NSApp.windows.filter(\.isVisible).map { "\(type(of: $0)) “\($0.title)”" }
  }
  throw DriverError(description: "waited 20 s for \(what), saw \(windows)")
}
