import AppKit

/// Types 100 characters into the file and reports when each one is on screen, as described in
/// bench/README.md. "On screen" follows the same rule as the first text.
@MainActor final class Typing: NSObject {
  private static let text = Array(repeating: "{\"key\": [1, \"x", count: 8).joined().prefix(100)
  /// US key codes, and whether Shift is down.
  nonisolated private static let keys: [Character: (UInt16, Bool)] = [
    "{": (33, true), "\"": (39, true), "k": (40, false), "e": (14, false), "y": (16, false),
    ":": (41, true), " ": (49, false), "[": (33, false), "1": (18, false), ",": (43, false),
    "x": (7, false),
  ]
  private static var path = ProcessInfo.processInfo.environment["SKYED_BENCH_KEYS"]
  private static var current: Typing?

  private let path: String
  private let textView: NSTextView
  private let start: Int
  private let sent = Sent()
  private var changed = 0
  /// When each change was drawn and handed to the window server.
  private var drawn: [CFTimeInterval] = []
  private var shown: [UInt64] = []
  private var link: CADisplayLink?

  private init(path: String, textView: NSTextView) {
    self.path = path
    self.textView = textView
    let text = textView.textStorage!.mutableString
    start = text.lineRange(for: NSRange(location: text.length / 2, length: 0)).location
  }

  static func start(in textView: NSTextView) {
    guard let path else { return }
    Self.path = nil
    let typing = Typing(path: path, textView: textView)
    current = typing
    typing.run()
  }

  private func run() {
    let caret = NSRange(location: start, length: 0)
    textView.setSelectedRange(caret)
    textView.scrollRangeToVisible(caret)
    NotificationCenter.default.addObserver(
      self, selector: #selector(textChanged), name: NSText.didChangeNotification, object: textView)
    // Runs after AppKit has drawn, which it does at the end of the same turn of the run loop.
    let observer = CFRunLoopObserverCreateWithHandler(
      nil, CFRunLoopActivity.beforeWaiting.rawValue, true, .max
    ) { [weak self] _, _ in MainActor.assumeIsolated { self?.didDraw() } }
    CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    link = textView.displayLink(target: self, selector: #selector(frame))
    link?.add(to: .main, forMode: .common)

    let window = textView.window!.windowNumber
    let sent = sent
    let text = String(Self.text)
    // Apple allows posting events from any thread.
    let app = NSApplication.shared
    Thread.detachNewThread {
      Thread.sleep(forTimeInterval: 1)
      for character in text {
        Self.press(character, in: app, window: window, sent: sent)
        Thread.sleep(forTimeInterval: 0.1)
      }
    }
  }

  nonisolated private static func press(
    _ character: Character, in app: NSApplication, window: Int, sent: Sent
  ) {
    let (code, shift) = keys[character]!
    for type in [NSEvent.EventType.keyDown, .keyUp] {
      let event = NSEvent.keyEvent(
        with: type, location: .zero, modifierFlags: shift ? .shift : [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window, context: nil,
        characters: String(character), charactersIgnoringModifiers: String(character),
        isARepeat: false, keyCode: code)!
      if type == .keyDown { sent.add(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) }
      app.postEvent(event, atStart: false)
    }
  }

  @objc private func textChanged(_: Notification) { changed += 1 }

  private func didDraw() {
    while drawn.count < changed { drawn.append(CACurrentMediaTime()) }
  }

  @objc private func frame(_ link: CADisplayLink) {
    while shown.count < drawn.count, link.timestamp >= drawn[shown.count] {
      shown.append(UInt64(link.targetTimestamp * 1_000_000_000))
    }
    if shown.count == Self.text.count { finish() }
  }

  private func finish() {
    link?.invalidate()
    Self.current = nil
    // Nothing was saved, and quitting shouldn't ask.
    textView.window?.isDocumentEdited = false
    let range = NSRange(location: start, length: Self.text.count)
    guard textView.textStorage!.mutableString.substring(with: range) == Self.text else {
      return NSLog("the typed text is wrong")
    }
    let lines = zip(sent.times, shown).map { "\($0) \($1)\n" }.joined()
    try? lines.write(toFile: path, atomically: true, encoding: .utf8)
  }
}

/// When each key was pressed, recorded on the thread that presses them.
private final class Sent: @unchecked Sendable {
  private let lock = NSLock()
  private var all: [UInt64] = []
  func add(_ time: UInt64) { lock.withLock { all.append(time) } }
  var times: [UInt64] { lock.withLock { all } }
}
