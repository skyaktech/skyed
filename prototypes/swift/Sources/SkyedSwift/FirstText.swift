import AppKit

/// Reports when the text of each opened file is on screen, as described in bench/README.md.
@MainActor final class FirstText: NSObject {
  private static let path = ProcessInfo.processInfo.environment["SKYED_BENCH_FIRST_TEXT"]
  private static var current: FirstText?

  private let path: String
  private let textView: NSTextView
  private var link: CADisplayLink?
  private var drawn: CFTimeInterval = 0

  private init(path: String, textView: NSTextView) {
    self.path = path
    self.textView = textView
  }

  static func report(when textView: NSTextView) {
    guard let path, let window = textView.window, textView.textStorage!.length > 0
    else { return }
    let report = FirstText(path: path, textView: textView)
    current = report
    // Lays out and draws the visible text now, and hands it to the window server.
    window.displayIfNeeded()
    CATransaction.flush()
    report.drawn = CACurrentMediaTime()
    report.link = textView.displayLink(target: report, selector: #selector(frame))
    report.link?.add(to: .main, forMode: .common)
  }

  /// The first refresh after drawing picks the text up, and `targetTimestamp` is when it shows.
  /// It uses the same clock as bench.
  @objc private func frame(_ link: CADisplayLink) {
    guard link.timestamp >= drawn else { return }
    let shown = UInt64(link.targetTimestamp * 1_000_000_000)
    link.invalidate()
    try? "\(shown)\n".write(toFile: path, atomically: true, encoding: .utf8)
    Self.current = nil
    Typing.start(in: textView)
  }
}
