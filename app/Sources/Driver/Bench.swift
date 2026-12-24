import AppKit

/// Reports when text and key presses are on screen, as described in bench/README.md.
@MainActor final class Bench: NSObject {
  private static let typed = Array(
    Array(repeating: "{\"key\": [1, \"x", count: 8).joined().prefix(100))
  private static var current: Bench?

  private let firstText: String
  /// Nil once the keys are typed. Only the first file gets them.
  private var keys: String?
  private var known: Set<ObjectIdentifier> = []
  private var link: CADisplayLink?
  /// When each thing that is being measured was drawn and handed to the window server.
  private var drawn: [CFTimeInterval] = []
  /// When the first refresh after that shows it.
  private var shown: [UInt64] = []
  private var isTyping = false
  private var changes = 0

  static func start(firstText: String, keys: String?) {
    let bench = Bench(firstText: firstText, keys: keys)
    current = bench
    // Runs after AppKit has drawn, which it does at the end of the same turn of the run loop.
    let observer = CFRunLoopObserverCreateWithHandler(
      nil, CFRunLoopActivity.beforeWaiting.rawValue, true, .max
    ) { _, _ in MainActor.assumeIsolated { bench.didDraw() } }
    CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
  }

  private init(firstText: String, keys: String?) {
    self.firstText = firstText
    self.keys = keys
  }

  private func didDraw() {
    if isTyping {
      while drawn.count < changes { drawn.append(CACurrentMediaTime()) }
      return
    }
    guard link == nil, let app = NSApp else { return }
    for window in app.windows where window.isVisible {
      guard let textView = window.textView, !textView.string.isEmpty,
        known.insert(ObjectIdentifier(textView)).inserted
      else { continue }
      window.displayIfNeeded()
      CATransaction.flush()
      drawn = [CACurrentMediaTime()]
      shown = []
      watch(textView)
      return
    }
  }

  private func watch(_ textView: NSTextView) {
    link = textView.displayLink(target: self, selector: #selector(frame))
    link?.add(to: .main, forMode: .common)
  }

  @objc private func frame(_ link: CADisplayLink) {
    while shown.count < drawn.count, link.timestamp >= drawn[shown.count] {
      shown.append(UInt64(link.targetTimestamp * 1_000_000_000))
    }
    guard shown.count == (isTyping ? Self.typed.count : 1) else { return }
    link.invalidate()
    self.link = nil
    if isTyping { return finishTyping() }
    write("\(shown[0])\n", to: firstText)
    if keys != nil { type() }
  }

  private func write(_ text: String, to path: String) {
    try! text.write(toFile: path, atomically: true, encoding: .utf8)
  }

  // MARK: Keys

  private var sent: [UInt64] = []
  private var textView: NSTextView!
  private var start = 0

  private func type() {
    textView = NSApp.windows.lazy.filter(\.isVisible).compactMap(\.textView).first!
    // Makes room, because highlighting stops above 1 MB and the largest samples are exactly that.
    let room = min(Self.typed.count, (textView.string as NSString).length)
    let end = NSRange(location: (textView.string as NSString).length - room, length: room)
    textView.insertText("", replacementRange: end)
    let text = textView.string as NSString
    start = text.lineRange(for: NSRange(location: text.length / 2, length: 0)).location
    let cursor = NSRange(location: start, length: 0)
    textView.setSelectedRange(cursor)
    textView.scrollRangeToVisible(cursor)
    isTyping = true
    (drawn, shown) = ([], [])
    NotificationCenter.default.addObserver(
      self, selector: #selector(textChanged), name: NSText.didChangeNotification, object: textView)
    watch(textView)
    let window = textView.window!.windowNumber
    // From another thread, because a busy main thread must not delay the keys.
    Thread.detachNewThread {
      Thread.sleep(forTimeInterval: 1)
      var sent: [UInt64] = []
      for character in Self.typed {
        sent.append(clock_gettime_nsec_np(CLOCK_UPTIME_RAW))
        for type in [NSEvent.EventType.keyDown, .keyUp] {
          let event = NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window, context: nil,
            characters: String(character), charactersIgnoringModifiers: String(character),
            isARepeat: false, keyCode: 0)!
          // Apple allows this from any thread.
          NSApplication.shared.postEvent(event, atStart: false)
        }
        let times = sent
        DispatchQueue.main.async { self.sent = times }
        Thread.sleep(forTimeInterval: 0.1)
      }
    }
  }

  @objc private func textChanged(_: Notification) { changes += 1 }

  private func finishTyping() {
    isTyping = false
    let range = NSRange(location: start, length: Self.typed.count)
    guard (textView.string as NSString).substring(with: range) == String(Self.typed) else {
      fatalError("the typed text is wrong")
    }
    // Nothing was saved, and quitting shouldn't ask.
    textView.window?.isDocumentEdited = false
    write(zip(sent, shown).map { "\($0) \($1)\n" }.joined(), to: keys!)
    keys = nil
  }
}
