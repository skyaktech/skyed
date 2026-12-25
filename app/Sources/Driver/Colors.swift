import AppKit

@MainActor func textView() -> NSTextView? { NSApp.keyWindow?.textView }

extension NSTextView {
  /// The color of every character in this range. Nil is the color of plain text.
  fileprivate func colors(in range: NSRange) -> [String?] {
    var colors: [String?] = []
    while colors.count < range.length {
      let index = range.location + colors.count
      var run = NSRange()
      let color = layoutManager?.temporaryAttribute(
        .foregroundColor, atCharacterIndex: index, longestEffectiveRange: &run, in: range)
      let name = (color as? NSColor).map { $0.type == .catalog ? $0.colorNameComponent : "\($0)" }
      colors += Array(repeating: name, count: max(run.upperBound - index, 1))
    }
    return colors
  }

  func has(_ color: String?, on text: String) -> Bool? {
    let range = (string as NSString).range(of: text)
    guard range.length > 0 else { return nil }
    return colors(in: range).allSatisfy { $0 == color } ? true : nil
  }

  /// The line numbers, and every visible word in its own color. If only a part of a word is
  /// selected, that part is on its own.
  var pieces: [(text: String, color: String?, rect: NSRect)] {
    let (text, visible, selection) = (string as NSString, visibleRange, selectedRange())
    let colors = colors(in: visible)
    let origin = textContainerOrigin
    var pieces = numbers.map { (text: $0.text, color: String?.none, rect: $0.rect) }
    var start = visible.location
    func isSpace(_ index: Int) -> Bool {
      Unicode.Scalar(text.character(at: index)).map(CharacterSet.whitespacesAndNewlines.contains)
        ?? false
    }
    for end in visible.location..<visible.upperBound {
      let next = end + 1
      let goesOn =
        next < visible.upperBound && !isSpace(next) && !isSpace(end)
        && colors[next - visible.location] == colors[end - visible.location]
        && selection.contains(next) == selection.contains(end)
      if goesOn { continue }
      if !isSpace(end) {
        let range = NSRange(start..<next)
        let glyphs = layoutManager!.glyphRange(
          forCharacterRange: range, actualCharacterRange: nil)
        let rect = layoutManager!.boundingRect(forGlyphRange: glyphs, in: textContainer!)
        pieces.append(
          (
            text.substring(with: range), colors[end - visible.location],
            rect.offsetBy(dx: origin.x, dy: origin.y)
          ))
      }
      start = next
    }
    return pieces
  }

  fileprivate var visibleRange: NSRange {
    let glyphs = layoutManager!.glyphRange(forBoundingRect: visibleRect, in: textContainer!)
    return layoutManager!.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
  }
}

/// The colors in one frame.
private struct Frame {
  let length: Int
  let range: NSRange
  let colors: [String?]
  let time = ContinuousClock.now

  @MainActor init(_ textView: NSTextView) {
    length = (textView.string as NSString).length
    range = textView.visibleRange
    colors = textView.colors(in: range)
  }

  /// Nil if the character isn't visible.
  func color(at index: Int) -> String?? {
    range.contains(index) ? colors[index - range.location] : nil
  }
}

@MainActor private var frames: [Frame] = []

/// Types one character and waits until the parser is done and the colors stay the same.
///
/// A character may go from its old color to its new one, but not back or through another one. A
/// typed one that ends up in the same color as the character before it, such as in a comment, has
/// to start with it too.
func watch(_ character: Character) throws -> (flickers: [String], milliseconds: Double) {
  nonisolated(unsafe) var observer: CFRunLoopObserver?
  let (before, cursor) = try onMain {
    let textView = textView()!
    frames = []
    // Runs after AppKit has drawn, which it does at the end of the same turn of the run loop.
    observer = CFRunLoopObserverCreateWithHandler(
      nil, CFRunLoopActivity.beforeWaiting.rawValue, true, .max
    ) { _, _ in MainActor.assumeIsolated { frames.append(Frame(textView)) } }
    return (Frame(textView), textView.selectedRange().location)
  }
  let start = ContinuousClock.now
  try onMain { CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes) }
  try press(String(character), code: 0, [])
  var last: [String?] = []
  var since = ContinuousClock.now
  while ContinuousClock.now - since < .milliseconds(100) {
    let now = try onMain { frames.last?.colors ?? [] }
    if now != last || isParsing() { (last, since) = (now, .now) }
    Thread.sleep(forTimeInterval: 0.01)
  }
  return try onMain {
    CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
    let text = textView()!.string as NSString
    // The first frames can be from before the key arrived.
    let after = Array(frames.drop { $0.length == before.length })
    guard let first = after.first, let end = after.last else { return (["nothing drawn"], 0) }
    let length = end.length - before.length
    var flickers: [String] = []
    for index in end.range.location..<end.range.upperBound {
      let final = end.color(at: index)
      let isTyped = (cursor..<cursor + length).contains(index)
      let isWrong: Bool
      if isTyped {
        isWrong =
          index > 0 && end.color(at: index - 1) == final
          && after.contains { $0.color(at: index) != $0.color(at: index - 1) }
      } else {
        let old = before.color(at: index < cursor ? index : index - length)
        let colors = ([old] + after.map { $0.color(at: index) }).compactMap(\.self)
        isWrong = zip(colors, colors.dropFirst()).count { $0 != $1 } > 1
      }
      if isWrong {
        let changed = text.substring(with: NSRange(location: index, length: 1))
        flickers.append("“\(changed)” at \(index) after the key “\(character)”")
      }
    }
    let time = (first.time - start) / .milliseconds(1)
    return (flickers, time)
  }
}

/// Whether a highlighter's thread has work. It waits otherwise.
private func isParsing() -> Bool {
  var threads: thread_act_array_t?
  var count: mach_msg_type_number_t = 0
  guard task_threads(mach_task_self_, &threads, &count) == KERN_SUCCESS, let threads else {
    return false
  }
  defer {
    for index in 0..<Int(count) { mach_port_deallocate(mach_task_self_, threads[index]) }
    let size = vm_size_t(Int(count) * MemoryLayout<thread_act_t>.stride)
    vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: threads)), size)
  }
  return (0..<Int(count)).contains { index in
    var info = thread_extended_info()
    var size = mach_msg_type_number_t(
      MemoryLayout<thread_extended_info>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
        thread_info(threads[index], thread_flavor_t(THREAD_EXTENDED_INFO), $0, &size)
      }
    }
    guard result == KERN_SUCCESS else { return false }
    let name = withUnsafeBytes(of: info.pth_name) {
      String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
    }
    return name == "Highlighter" && info.pth_run_state != TH_STATE_WAITING
  }
}
