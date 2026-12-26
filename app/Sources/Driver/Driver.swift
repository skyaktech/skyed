import AppKit
import Synchronization

/// Uses Skyed like a person would, from inside the app, because sending keys from outside needs the
/// Accessibility permission. Runs the steps in the file `SKYED_DRIVER_STEPS` names and writes what
/// it saw to `SKYED_DRIVER_SEEN`.
@_cdecl("skyed_start_driver")
public func start() {
  let environment = ProcessInfo.processInfo.environment
  if let path = environment["SKYED_BENCH_FIRST_TEXT"] {
    return MainActor.assumeIsolated {
      Bench.start(firstText: path, keys: environment["SKYED_BENCH_KEYS"])
    }
  }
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
  // AppKit asks this when it draws. Buttons only have the accent color in the window with the focus.
  replace(
    Selector(("hasKeyAppearance")), of: NSWindow.self,
    with: #selector(getter: NSWindow.isFrontWindow))
  method_exchangeImplementations(
    class_getInstanceMethod(NSWindow.self, #selector(NSWindow.makeKeyAndOrderFront))!,
    class_getInstanceMethod(NSWindow.self, #selector(NSWindow.noteAndMakeKeyAndOrderFront))!)
  MainActor.assumeIsolated {
    Dialog.install()
    MacOSDock.watch()
    recordDrawing()
  }
  // After every step, because the last one can quit Skyed.
  let output = Mutex(Output())
  @Sendable func note(_ change: (inout Output) -> Void) {
    output.withLock {
      change(&$0)
      try! JSONEncoder().encode($0).write(to: URL(filePath: seen), options: .atomic)
    }
  }
  // Tells quitting from crashing.
  NotificationCenter.default.addObserver(
    forName: NSApplication.willTerminateNotification, object: nil, queue: nil
  ) { _ in note { $0.hasQuit = true } }
  Thread.detachNewThread {
    do {
      for step in try JSONDecoder().decode(
        [Step].self, from: Data(contentsOf: URL(filePath: steps)))
      {
        let seen = try run(step)
        note { if let seen { $0.seen.append(seen) } }
      }
    } catch {
      note { $0.error = "\(error)" }
    }
    // Not through Skyed, so that a test that wants to quit has to do that itself.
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
    let front = modalWindow ?? visibleWindows.first
    return front?.attachedSheet ?? front
  }
  /// The one that Skyed last put in front goes first. `orderedWindows` can differ, because macOS
  /// keeps the windows of a background app behind the one that has the focus. Has only the tab that
  /// shows, although AppKit calls the ones behind it visible too.
  fileprivate var visibleWindows: [NSWindow] {
    let visible = orderedWindows.filter { $0.isVisible && $0.shownTab === $0 }
    var windows: [NSWindow] = []
    for window in putInFront.reversed().map(\.shownTab) + visible
    where visible.contains(window) && !windows.contains(window) { windows.append(window) }
    return windows
  }
}

/// Every window once, the last one that was put in front at the end.
@MainActor private var putInFront: [NSWindow] = []

extension NSWindow {
  fileprivate var shownTab: NSWindow {
    tabbedWindows == nil ? self : tabGroup?.selectedWindow ?? self
  }
  fileprivate func noteInFront() {
    putInFront.removeAll { $0 === self }
    putInFront.append(self)
  }
  @objc fileprivate func noteAndMakeKeyAndOrderFront(_ sender: Any?) {
    if self is NSSavePanel, isVisible { Dialog.wasPutInFrontAgain = true }
    noteInFront()
    noteAndMakeKeyAndOrderFront(sender)  // The original, because the two are exchanged.
  }
  @objc fileprivate var isFrontWindow: Bool { NSApp.frontWindow === self }
}

extension NSView {
  @objc fileprivate var canGetFocus: Bool { acceptsFirstResponder && !isHiddenOrHasHiddenAncestor }
}

extension NSPasteboard {
  @objc fileprivate class var forTests: NSPasteboard { testPasteboard }
}
nonisolated(unsafe) private let testPasteboard = NSPasteboard.withUniqueName()

public enum Step: Codable, Sendable {
  case type(String)
  /// A key with modifiers, such as "cmd+shift+s", "delete", "return" or "left". With "hold+" before
  /// it, macOS sends it again because the key is still down.
  case press(String)
  /// Waits until Skyed shows this, then notes everything it shows.
  case see(Expected)
  /// Puts the window or tab with this title in front, as opening its file again does. A click does
  /// the same, unless the tab that shows is asking something. macOS then ignores clicks on others.
  case front(String)
  /// Minimizes the window with this title.
  case minimize(String)
  /// Presses the red button of the frontmost window.
  case closeWindow
  /// Closes the tab with this title, as the button in the tab does.
  case closeTab(String)
  /// Moves the tab that shows to a window of its own, as dragging it out does.
  case moveTabOut
  /// Makes the frontmost window this wide.
  case resize(width: Double)
  /// Scrolls down this many points, or up.
  case scroll(Double)
  /// Starts to type a character that takes several keys, such as an accent, but doesn't finish it.
  case compose(String)
  /// Waits until the frontmost window has this title, then notes everything it shows.
  case seeFile(String)
  /// Waits until the Save dialog suggests this file, then notes everything Skyed shows. On a busy Mac
  /// it starts with the Documents folder, and only then goes to the right one.
  case seeSuggestion(path: String)
  /// Picks this file in the Open or Save dialog that is showing.
  case choose(path: String)
  /// Closes the Open or Save dialog that is showing.
  case cancel
  /// Waits until Skyed has put the dialog that is showing in front once more.
  case seeDialogAgain
  /// Puts text on the clipboard that Skyed uses during the tests.
  case copy(String)
  /// Presses a button in the alert that is showing.
  case click(String)
  /// Writes to a file, as another app would.
  case write(String, path: String)
  /// Deletes a file, as another app would.
  case delete(path: String)
  /// Waits until the test has made this file.
  case wait(path: String)
  /// Waits until the first place with this text has this color, or none.
  case seeColor(of: String, String?)
  /// Types while it watches the colors of every frame, then notes everything Skyed shows.
  case watch(typing: String)
  /// Presses a button in the frontmost window, by its title or accessibility label.
  case push(String)
  /// Puts the cursor before this UTF-16 unit of the text, as a click there would.
  case clickText(Int)
  /// Waits until the find bar says this, then notes everything Skyed shows.
  case seeFind(String)
  /// Types into the find bar. Until the search is done, it keeps checking how long the window takes
  /// to respond. Then notes everything Skyed shows.
  case watchSearch(typing: String)
  /// Scrolls down this many points, or up, again and again. Then notes everything Skyed shows and how
  /// long it took to draw the text at each place.
  case watchScroll(Double, times: Int)
  /// Presses these keys one after the other. Then notes everything Skyed shows and how long each took
  /// until it was drawn.
  case watchKeys([String])
  /// Presses Cmd+S. Until the file is saved, it keeps checking how long the window takes to respond.
  /// Then notes everything Skyed shows.
  case watchSave
  /// Waits 5 seconds, as bench does before it reads the memory. Then notes everything Skyed shows.
  case settle
  /// Switches macOS to dark or light, but only for Skyed.
  case switchMacOS(dark: Bool)
  /// Waits until what Skyed has drawn is dark or light, then notes everything it shows, with the
  /// contrast of all text.
  case seeTexts(dark: Bool)
  /// Chooses an item in the menu bar, which macOS lets people do with the keyboard too.
  case menu(String)
  /// The same, but if the item is off, this does nothing.
  case tryMenu(String)
  /// Replaces this many UTF-16 units before the cursor. Holding down a key and picking an accent
  /// does that, and so do some input methods. With 0, this ends what `compose` started.
  case insert(String, replacing: Int)
  /// Turns on "Keyboard navigation" of System Settings, but only for Skyed. It is off unless someone
  /// turns it on.
  case navigateWithKeyboard
  /// Waits until this has the focus: the label of a field, the title of a button, or "Text".
  case seeFocus(String)
  /// Notes everything Skyed shows, and what VoiceOver finds in the window or the sheet on top.
  case seeElements
  /// Notes everything Skyed shows, and the line that VoiceOver reads after the cursor has moved.
  case hearLine
  /// Waits until Skyed has told VoiceOver to say this.
  case hear(String)
  /// Waits until Skyed has quit by itself. Only as the last step.
  case quit

  public enum Expected: String, Codable, Sendable { case window, dialog, alert, noWindow }
}

/// What the frontmost window of Skyed showed.
public struct Seen: Codable, Equatable, Sendable {
  public var title = ""
  public var subtitle = ""
  /// Empty above 2 million UTF-16 units, because reporting it takes long.
  public var text = ""
  public var rows: [Row] = []
  public var isEdited = false
  public var canUndo = false
  /// How many windows are on screen. Tabs in the same window count as one.
  public var windows = 0
  /// The titles of all tabs in the window, from left to right. Empty if it has no tab bar.
  public var tabs: [String] = []
  /// How many UTF-16 units are before the cursor.
  public var cursor = 0
  public var cursorIsVisible = false
  /// Whether input methods are told the place where the character after the cursor is drawn.
  public var cursorIsAtItsCharacter = false
  public var width = 0.0
  public var selection = ""
  /// What the find bar says. Nil if there is no find bar.
  public var findStatus: String?
  /// The buttons in the window that can't be pressed.
  public var disabledButtons: [String] = []
  /// All text in the alert, if there is one.
  public var alert: String?
  /// The button that Return presses. Alerts ignore the Return key of the driver.
  public var defaultButton: String?
  public var defaultButtonIsEnabled = false
  /// The buttons in the alert that no key presses.
  public var buttonsWithoutKey: [String] = []
  /// The folder and name that the Save dialog suggests.
  public var suggestedFile: String?
  /// Characters that had a wrong color for a moment while the driver was watching.
  public var flickers: [String] = []
  /// For each key that was watched, how long Skyed took to draw it.
  public var keyMilliseconds: [Double] = []
  /// How long the window took to respond, each time it was checked while it searched, scrolled or
  /// saved, and for each key of `watchKeys`.
  public var responseMilliseconds: [Double] = []
  /// "Memory" in Activity Monitor.
  public var memoryMB = 0.0
  /// What the next key goes to: the label of a field, the title of a button, or "Text".
  public var focus: String?
  /// All text in the window, and how well it can be read.
  public var texts: [ShownText] = []
  /// What VoiceOver finds.
  public var elements: [Element] = []
  public var spokenLine: SpokenLine?
}

extension Seen {
  fileprivate func with(_ milliseconds: [Double]) -> Seen {
    var seen = self
    seen.responseMilliseconds = milliseconds
    return seen
  }
}

public struct Output: Codable, Sendable {
  public var seen: [Seen] = []
  public var error: String?
  public var hasQuit = false
}

struct DriverError: Error, CustomStringConvertible { let description: String }

private func run(_ step: Step) throws -> Seen? {
  switch step {
  case .type(let text):
    for character in text { try press(String(character), code: 0, []) }
  case .press(let keys): try press(keys)
  case .see(let expected):
    return try waitFor("\(expected)") { look(for: expected) }
  case .seeFile(let title):
    return try waitFor("the window \(title)") {
      look(for: .window).flatMap { $0.title == title ? $0 : nil }
    }
  case .seeSuggestion(let path):
    return try waitFor("the dialog to suggest \(path)") {
      look(for: .dialog).flatMap { $0.suggestedFile?.hasSuffix(path) == true ? $0 : nil }
    }
  case .front(let title):
    try waitFor("the window \(title)") {
      let window = NSApp.windows.first { $0.title == title }
      window?.tabGroup?.selectedWindow = window
      window?.makeKeyAndOrderFront(nil)
      return window.map { _ in true }
    }
  case .minimize(let title):
    let window = try waitFor("the window \(title)") {
      let window = NSApp.windows.first { $0.title == title }
      window?.miniaturize(nil)
      return window
    }
    try waitFor("\(title) to be minimized") { MacOSDock.has(window) ? true : nil }
  case .closeWindow:
    try onMain { NSApp.keyWindow!.standardWindowButton(.closeButton)!.performClick(nil) }
  case .closeTab(let title):
    try onMain { NSApp.windows.first { $0.title == title }!.performClose(nil) }
  case .moveTabOut:
    try onMain {
      let window = NSApp.keyWindow!
      window.moveTabToNewWindow(nil)
      window.noteInFront()
    }
  case .resize(let width):
    try onMain {
      let window = NSApp.keyWindow!
      window.setContentSize(NSSize(width: width, height: window.contentLayoutRect.height))
    }
  case .scroll(let distance): try onMain { scroll(distance) }
  case .watchScroll(let distance, let times):
    let milliseconds = try (0..<times).map { _ in
      try timeUntilDrawn { try onMain { scroll(distance) } }
    }
    return try waitFor("window") { look(for: .window) }.with(milliseconds)
  case .watchKeys(let keys):
    let milliseconds = try keys.map { key in try timeUntilDrawn { try press(key) } }
    return try waitFor("window") { look(for: .window) }.with(milliseconds)
  case .compose(let text):
    try onMain {
      (NSApp.keyWindow?.firstResponder as? NSTextView)?.setMarkedText(
        text, selectedRange: NSRange(location: text.utf16.count, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0))
    }
  case .choose(let path):
    try waitFor("a dialog") { Dialog.answer(URL(filePath: path)) }
    try waitFor("the dialog to close") { Dialog.showing == nil ? true : nil }
  case .cancel:
    try waitFor("a dialog") { Dialog.answer(nil) }
    try waitFor("the dialog to close") { Dialog.showing == nil ? true : nil }
  case .seeDialogAgain:
    try waitFor("the dialog to be put in front again") { Dialog.wasPutInFrontAgain ? true : nil }
  case .copy(let text):
    try onMain {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
    }
  case .click(let title):
    let clicked = try waitFor("the button \(title)") {
      let button = alert()?.buttons.first { $0.title == title }
      let window = button?.window
      button?.performClick(nil)
      return window
    }
    // It fades out, and the next step must not take it for a new alert.
    try waitFor("the alert to close") { clicked.isVisible ? nil : true }
  case .write(let text, let path):
    try Data(text.utf8).write(to: URL(filePath: path))
  case .delete(let path):
    try FileManager.default.removeItem(atPath: path)
  case .wait(let path):
    try waitFor(path) { FileManager.default.fileExists(atPath: path) ? true : nil }
  case .seeColor(let text, let color):
    try waitFor("“\(text)” in \(color ?? "no color")") { textView()?.has(color, on: text) }
  case .watch(let text):
    let keys = try text.map(watch)
    var seen = try waitFor("window") { look(for: .window) }
    seen.flickers = keys.flatMap(\.flickers)
    seen.keyMilliseconds = keys.map(\.milliseconds)
    return seen
  case .push(let name):
    try waitFor("the button \(name)") {
      let button = NSApp.keyWindow?.buttons.first { $0.name == name && $0.isEnabled }
      button?.performClick(nil)
      return button.map { _ in true }
    }
  case .clickText(let position):
    try onMain {
      NSApp.keyWindow!.makeFirstResponder(textView())
      textView()!.setSelectedRange(NSRange(location: position, length: 0))
    }
  case .seeFind(let status):
    return try waitFor("the find bar to say “\(status)”") {
      look(for: .window).flatMap { $0.findStatus == status ? $0 : nil }
    }
  case .watchSearch(let text):
    return try watch(until: "the search is done") {
      for character in text { try $0 { try press(String(character), code: 0, []) } }
    } isDone: {
      NSApp.keyWindow?.findStatus != "Searching…"
    }
  case .watchSave:
    return try watch(until: "the file is saved") {
      try $0 { try press("s", code: 0, .command) }
    } isDone: {
      NSApp.keyWindow?.isDocumentEdited == false
    }
  case .settle:
    Thread.sleep(forTimeInterval: 5)
    return try waitFor("window") { look(for: .window) }
  case .switchMacOS(let dark): try onMain { try setMacOSAppearance(dark: dark) }
  case .seeTexts(let dark):
    var seen = try waitFor("a \(dark ? "dark" : "light") window") {
      textView()?.wasDrawnDark == dark ? look(for: .window) : nil
    }
    seen.texts = try onMain { NSApp.keyWindow!.texts }
    return seen
  case .menu(let title):
    try waitFor("the menu item \(title)") { chooseMenuItem(title) ? true : nil }
  case .tryMenu(let title): try onMain { _ = chooseMenuItem(title) }
  case .insert(let text, let count):
    try onMain {
      let textView = NSApp.keyWindow?.firstResponder as? NSTextView
      let cursor = textView?.selectedRange().location ?? 0
      let old =
        count == 0
        ? NSRange(location: NSNotFound, length: 0)
        : NSRange(location: cursor - count, length: count)
      textView?.insertText(text, replacementRange: old)
    }
  case .navigateWithKeyboard:
    replace(
      #selector(getter: NSView.canBecomeKeyView), of: NSView.self,
      with: #selector(getter: NSView.canGetFocus))
  case .seeFocus(let name):
    try waitFor("the focus on \(name)") { NSApp.keyWindow?.focus == name ? true : nil }
  case .seeElements:
    let (title, seen) = try titleAndWindow()
    var new = seen
    new.elements = try onMain { try VoiceOver.elements(inWindow: title) }
    return new
  case .hearLine:
    var (title, seen) = try titleAndWindow()
    let start = CACurrentMediaTime()
    seen.spokenLine = try onMain { try VoiceOver.lineWithCursor(inWindow: title) }
    return seen.with([(CACurrentMediaTime() - start) * 1000])
  case .hear(let text):
    try waitFor("“\(text)”") { VoiceOver.announcements.contains(text) ? true : nil }
  case .quit:
    // Quitting ends this thread too.
    try waitFor("Skyed to quit") { nil as Bool? }
  }
  return nil
}

@MainActor private func chooseMenuItem(_ title: String) -> Bool {
  for menu in NSApp.mainMenu!.items.compactMap(\.submenu) {
    menu.update()
    let index = menu.indexOfItem(withTitle: title)
    guard index >= 0, menu.item(at: index)!.isEnabled else { continue }
    menu.performActionForItem(at: index)
    return true
  }
  return false
}

private func titleAndWindow() throws -> (String, Seen) {
  try waitFor("a window") {
    let seen = look(for: .window) ?? look(for: .alert)
    return seen.map { ($0.title, $0) }
  }
}

@MainActor private func scroll(_ distance: Double) {
  let clipView = textView()!.enclosingScrollView!.contentView
  var bounds = clipView.bounds
  bounds.origin.y += distance
  clipView.scroll(to: clipView.constrainBoundsRect(bounds).origin)
  clipView.enclosingScrollView!.reflectScrolledClipView(clipView)
}

private func timeUntilDrawn(_ body: () throws -> Void) throws -> Double {
  let start = CACurrentMediaTime()
  try body()
  try onMain {
    NSApp.keyWindow!.displayIfNeeded()
    CATransaction.flush()
  }
  return (CACurrentMediaTime() - start) * 1000
}

/// Starts something that takes long, and keeps checking how long the window takes to respond until
/// it is done.
private func watch(
  until what: String, _ start: ((() throws -> Void) throws -> Void) throws -> Void,
  isDone: @escaping @MainActor () -> Bool
) throws -> Seen {
  var times: [Double] = []
  func time<T>(_ body: () throws -> T) rethrows -> T {
    let start = CACurrentMediaTime()
    defer { times.append((CACurrentMediaTime() - start) * 1000) }
    return try body()
  }
  try start { try time($0) }
  let end = Date(timeIntervalSinceNow: 40)
  while try !time({ try onMain(isDone) }) {
    guard Date() < end else { throw DriverError(description: "waited 40 s until \(what)") }
    Thread.sleep(forTimeInterval: 0.005)
  }
  return try waitFor("window") { look(for: .window) }.with(times)
}

/// The same number that bench reads from outside.
private func memoryMB() -> Double {
  var info = task_vm_info_data_t()
  var count = mach_msg_type_number_t(
    MemoryLayout.size(ofValue: info) / MemoryLayout<natural_t>.size)
  let result = withUnsafeMutablePointer(to: &info) {
    $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
      task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
    }
  }
  precondition(result == KERN_SUCCESS)
  return Double(info.phys_footprint) / 1_048_576
}

// MARK: Minimized windows

/// Knows when windows have arrived in the Dock, and when they are back. That can take 10 seconds if the Mac
/// is busy. After 8, AppKit goes on, and `isMiniaturized` is wrong until the window has arrived.
@MainActor private enum MacOSDock {
  private static var windows: Set<ObjectIdentifier> = []
  private static var onTheirWay: Set<ObjectIdentifier> = []

  static func has(_ window: NSWindow) -> Bool { windows.contains(ObjectIdentifier(window)) }

  /// Whether a window is on its way there or back.
  static var isBusy: Bool {
    !onTheirWay.isEmpty || NSApp.windows.contains { has($0) && $0.isVisible }
  }

  static func watch() {
    observe(NSWindow.willMiniaturizeNotification) { onTheirWay.insert($0) }
    observe(NSWindow.didMiniaturizeNotification) {
      onTheirWay.remove($0)
      windows.insert($0)
    }
    observe(NSWindow.didDeminiaturizeNotification) { windows.remove($0) }
    // A new window can get the identifier of one that is gone.
    observe(NSWindow.willCloseNotification) {
      onTheirWay.remove($0)
      windows.remove($0)
    }
  }

  private static func observe(
    _ name: Notification.Name, _ body: @escaping @MainActor (ObjectIdentifier) -> Void
  ) {
    NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) {
      let window = ObjectIdentifier($0.object as! NSWindow)
      MainActor.assumeIsolated { body(window) }
    }
  }
}

// MARK: Dialogs

/// The Open and Save dialogs run in another process, which only takes real clicks and keys. So this
/// closes the dialog with Cancel and tells Skyed that the person picked a file.
@MainActor private enum Dialog {
  static var answer: URL?
  static var wasPutInFrontAgain = false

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
        panel.noteInFront()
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
  case "tab": ("\t", 48)
  case "backtab": ("\u{19}", 48)  // What a keyboard sends for Tab with Shift.
  case "escape": ("\u{1B}", 53)
  case "space": (" ", 49)
  case "left": ("\u{F702}", 123)
  case "right": ("\u{F703}", 124)
  case "down": ("\u{F701}", 125)
  case "up": ("\u{F700}", 126)
  default: (name, 0)
  }
}

private func press(_ keys: String) throws {
  var parts = keys.components(separatedBy: "+")
  let isRepeat = parts.first == "hold"
  if isRepeat { parts.removeFirst() }
  let (characters, code) = key(parts.removeLast())
  let modifiers = parts.reduce(into: NSEvent.ModifierFlags()) {
    $0.formUnion(["cmd": .command, "shift": .shift, "alt": .option, "ctrl": .control][$1]!)
  }
  try press(
    modifiers.contains(.shift) ? characters.uppercased() : characters, code: code, modifiers,
    isRepeat: isRepeat)
}

func press(
  _ characters: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags, isRepeat: Bool = false
) throws {
  try onMain {
    for type in [NSEvent.EventType.keyDown, .keyUp] {
      let event = NSEvent.keyEvent(
        with: type, location: .zero, modifierFlags: modifiers,
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: NSApp.keyWindow?.windowNumber ?? 0, context: nil, characters: characters,
        charactersIgnoringModifiers: characters, isARepeat: isRepeat && type == .keyDown,
        keyCode: code)!
      // The front window goes first, then the menu. NSApplication only passes on keys for the menu
      // while Skyed is in the background.
      // Those with an arrow aren't in the menu.
      let isInMenu = modifiers.contains(.command) && !(123...126).contains(code)
      if isInMenu || (modifiers.contains(.control) && code == 48) {
        if type == .keyDown, NSApp.keyWindow?.performKeyEquivalent(with: event) == true { return }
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
  // The one in front goes first.
  for window in [NSApp.keyWindow].compactMap(\.self) + NSApp.windows
  where window.isVisible && !(window is NSSavePanel) {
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
  guard !MacOSDock.isBusy else { return nil }
  let alert = alert()
  let windows = NSApp.visibleWindows.filter { !($0 is NSPanel) }
  let dialog = Dialog.showing
  switch expected {
  case .window: guard alert == nil, dialog == nil, !windows.isEmpty else { return nil }
  case .dialog: guard dialog != nil else { return nil }
  case .alert: guard alert != nil else { return nil }
  case .noWindow: guard windows.isEmpty, alert == nil, dialog == nil else { return nil }
  }

  var seen = Seen(windows: windows.count, alert: alert?.text, memoryMB: memoryMB())
  seen.focus = NSApp.keyWindow?.focus
  let defaultButton = alert?.buttons.first?.window?.defaultButtonCell
  seen.defaultButton = defaultButton?.title
  seen.defaultButtonIsEnabled = defaultButton?.isEnabled ?? false
  seen.buttonsWithoutKey =
    alert?.buttons.filter { $0.keyEquivalent.isEmpty && $0.cell !== defaultButton }.map(\.title)
    ?? []
  if let dialog, !(dialog is NSOpenPanel), let folder = dialog.directoryURL {
    seen.suggestedFile = folder.appending(path: dialog.nameFieldStringValue).path
  }
  if let window = windows.first {
    seen.title = window.title
    seen.subtitle = window.subtitle
    seen.width = window.frame.width
    seen.isEdited = window.isDocumentEdited
    seen.tabs = window.tabbedWindows?.map(\.title) ?? []
    seen.canUndo = window.undoManager?.canUndo ?? false
    seen.findStatus = window.findStatus
    seen.disabledButtons = window.buttons.filter { !$0.isEnabled }.map(\.name)
    if let textView = window.textView {
      if textView.textStorage!.length <= 2_000_000 { seen.text = textView.string }
      seen.rows = textView.rows
      seen.cursor = textView.selectedRange().location
      seen.selection = textView.textStorage!.mutableString.substring(with: textView.selectedRange())
      let cursor = textView.firstRect(
        forCharacterRange: NSRange(location: seen.cursor, length: 0), actualRange: nil)
      var visible = window.convertToScreen(textView.convert(textView.visibleRect, to: nil))
      // The find bar covers the top of the text.
      if let scrollView = textView.enclosingScrollView, scrollView.isFindBarVisible,
        let bar = scrollView.findBarView
      {
        let bottom = window.convertToScreen(bar.convert(bar.bounds, to: nil)).minY
        visible.size.height = min(visible.maxY, bottom) - visible.minY
      }
      seen.cursorIsAtItsCharacter = textView.isDrawn(at: cursor, characterAt: seen.cursor)
      visible.origin.x += textView.textContainerOrigin.x  // The line numbers are before the text.
      seen.cursorIsVisible =
        visible.minY <= cursor.minY && cursor.maxY <= visible.maxY && visible.minX <= cursor.minX
    }
  }
  return seen
}

extension NSWindow {
  /// The one with the file, and not the one that AppKit puts into a text field to edit it.
  var textView: NSTextView? {
    contentView?.all.lazy.compactMap { $0 as? NSTextView }.first { !$0.isFieldEditor }
  }
  fileprivate var focus: String? {
    // While a text field has the focus, AppKit puts a text view into it.
    let editor = firstResponder as? NSTextView
    let view =
      editor?.isFieldEditor == true ? editor?.delegate as? NSView : firstResponder as? NSView
    return (view as? NSButton)?.name ?? view?.accessibilityLabel()
  }
  fileprivate var buttons: [NSButton] {
    contentView?.all.compactMap { $0 as? NSButton }.filter { !$0.isHiddenOrHasHiddenAncestor } ?? []
  }
  fileprivate var findStatus: String? {
    contentView?.all.lazy.compactMap { $0 as? NSTextField }.first {
      $0.identifier?.rawValue == "find-status" && !$0.isHiddenOrHasHiddenAncestor
    }?.stringValue
  }
}

extension NSTextView {
  fileprivate func isDrawn(at place: NSRect, characterAt index: Int) -> Bool {
    guard let layoutManager, index < textStorage!.length else { return false }
    let glyph = layoutManager.glyphIndexForCharacter(at: index)
    var rect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
    rect.origin.x += layoutManager.location(forGlyphAt: glyph).x + textContainerOrigin.x
    rect.origin.y += textContainerOrigin.y
    let onScreen = window!.convertToScreen(convert(rect, to: nil))
    return abs(onScreen.minX - place.minX) < 1 && abs(onScreen.midY - place.midY) < 2
  }
}

extension NSButton {
  fileprivate var name: String { accessibilityLabel() ?? title }
}

extension NSView {
  var all: [NSView] { [self] + subviews.flatMap(\.all) }
}

// MARK: Threads

func onMain<T: Sendable>(_ body: @escaping @MainActor () throws -> T) throws -> T {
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
