import AppKit

/// A row of text on screen. A long line that wraps has several.
public struct Row: Codable, Equatable, Sendable {
  /// What Skyed has drawn to the left of the row.
  public var number: String?
  /// Where the row starts, in UTF-16 units.
  public var start: Int
  /// The first characters.
  public var text: String
}

/// What is drawn in a text view, besides its text. Drawing a part again replaces what was there, so
/// this also has the numbers that Skyed forgot to draw again.
@MainActor private var drawn: [ObjectIdentifier: [(text: String, rect: NSRect)]] = [:]
@MainActor private var drawing: ObjectIdentifier?
/// Whether each text view was dark when it was last drawn completely.
@MainActor private var drawnDark: [ObjectIdentifier: Bool] = [:]

@MainActor func recordDrawing() {
  let background = class_getInstanceMethod(
    NSTextView.self, #selector(NSTextView.drawBackground(in:)))!
  typealias Background = @convention(c) (NSTextView, Selector, NSRect) -> Void
  let oldBackground = unsafeBitCast(method_getImplementation(background), to: Background.self)
  let newBackground: @convention(block) (NSTextView, NSRect) -> Void = { view, rect in
    let id = ObjectIdentifier(view)
    drawing = id
    if rect.contains(view.visibleRect) {
      drawnDark[id] = view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
    drawn[id, default: []].removeAll { rect.contains(NSPoint(x: $0.rect.midX, y: $0.rect.midY)) }
    oldBackground(view, #selector(NSTextView.drawBackground(in:)), rect)
  }
  method_setImplementation(background, imp_implementationWithBlock(newBackground))

  let selector = #selector(NSString.draw(at:withAttributes:))
  let string = class_getInstanceMethod(NSString.self, selector)!
  typealias Draw = @convention(c) (NSString, Selector, NSPoint, NSDictionary?) -> Void
  let oldDraw = unsafeBitCast(method_getImplementation(string), to: Draw.self)
  let newDraw: @convention(block) (NSString, NSPoint, NSDictionary?) -> Void = {
    text, point, attributes in
    oldDraw(text, selector, point, attributes)
    guard let drawing else { return }
    let size = text.size(withAttributes: attributes as? [NSAttributedString.Key: Any])
    let new = (text: text as String, rect: NSRect(origin: point, size: size))
    // If only a part of a number is drawn again, it is still there once.
    drawn[drawing]?.removeAll { $0 == new }
    drawn[drawing]?.append(new)
  }
  method_setImplementation(string, imp_implementationWithBlock(newDraw))
}

extension NSTextView {
  /// Nil if it hasn't been drawn yet.
  var wasDrawnDark: Bool? {
    window?.displayIfNeeded()
    return drawnDark[ObjectIdentifier(self)]
  }

  /// Every line number on screen.
  var numbers: [(text: String, rect: NSRect)] {
    (drawn[ObjectIdentifier(self)] ?? []).filter { isVisible($0.rect) }
  }

  /// Every row that is at least half visible, and every number that isn't next to a row.
  var rows: [Row] {
    // Finishes the frame, which only draws what Skyed has marked as changed.
    window?.displayIfNeeded()
    CATransaction.flush()
    let (layoutManager, container) = (layoutManager!, textContainer!)
    let origin = textContainerOrigin
    var fragments: [(rect: NSRect, start: Int, text: String)] = []
    let glyphs = layoutManager.glyphRange(
      forBoundingRect: visibleRect.offsetBy(dx: -origin.x, dy: -origin.y), in: container)
    let text = textStorage!.mutableString
    layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, glyphs, _ in
      let range = layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
      let start = text.substring(
        with: NSRange(location: range.location, length: min(range.length, 40)))
      fragments.append((rect, range.location, start.trimmingCharacters(in: .newlines)))
    }
    if layoutManager.extraLineFragmentTextContainer != nil {
      fragments.append((layoutManager.extraLineFragmentRect, text.length, ""))
    }

    // A number that is cut off, or on top of the text, doesn't count.
    var numbers = (drawn[ObjectIdentifier(self)] ?? []).filter {
      $0.rect.minX >= 0 && $0.rect.maxX <= origin.x
    }
    var rows: [Row] = []
    for fragment in fragments {
      let rect = fragment.rect.offsetBy(dx: 0, dy: origin.y)
      // One that sticks out isn't level with the text.
      let level = rect.insetBy(dx: 0, dy: -0.6)
      let isHere = { (rect: NSRect) in level.minY <= rect.minY && rect.maxY <= level.maxY }
      let here = numbers.filter { isHere($0.rect) }
      numbers.removeAll { isHere($0.rect) }
      guard isVisible(rect) else { continue }
      rows.append(
        Row(
          number: here.isEmpty ? nil : here.map(\.text).joined(separator: " and "),
          start: fragment.start, text: fragment.text))
    }
    return rows
      + numbers.filter { isVisible($0.rect) }.map {
        Row(number: $0.text, start: -1, text: "no row")
      }
  }

  private func isVisible(_ rect: NSRect) -> Bool {
    (visibleRect.minY..<visibleRect.maxY).contains(rect.midY)
  }
}
