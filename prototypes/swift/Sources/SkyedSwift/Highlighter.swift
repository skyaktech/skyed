import AppKit
import Neon
import RangeState
import SwiftTreeSitter
import TreeSitterClient
import TreeSitterJSON
import TreeSitterRust

/// Does what Neon's TextViewHighlighter does, but styles only the visible text. Neon's own styles
/// everything that a change made stale. In a 1 MB JSON file with broken syntax that is most of the
/// file, and took about 440 ms for a single key press.
@MainActor final class Highlighter: NSObject, @preconcurrency NSTextStorageDelegate {
  /// PLAN.md: highlighting switches off above 1 MB.
  private static let limit = 1_000_000
  private let textView: NSTextView
  private let client: TreeSitterClient
  private let styler: TextSystemStyler<TextViewSystemInterface>
  private let stale = RangeInvalidationBuffer()

  init?(_ textView: NSTextView, extension fileExtension: String, bytes: Int) {
    guard bytes <= Self.limit else { return nil }
    self.textView = textView
    do {
      let language: LanguageConfiguration
      switch fileExtension.lowercased() {
      case "json": language = try LanguageConfiguration(tree_sitter_json(), name: "JSON")
      case "rs": language = try LanguageConfiguration(tree_sitter_rust(), name: "Rust")
      default: return nil
      }
      let interface = TextViewSystemInterface(textView: textView) { token in
        Self.color(for: token.name).map { [.foregroundColor: $0] } ?? [:]
      }
      client = try TreeSitterClient(
        rootLanguageConfig: language,
        configuration: .init(
          contentSnapshopProvider: { .init(string: textView.string, limit: $0) },
          lengthProvider: { textView.textStorage!.length },
          invalidationHandler: { [stale] in stale.invalidate(.set($0)) },
          locationTransformer: { _ in nil }))
      styler = TextSystemStyler(
        textSystem: interface,
        tokenProvider: client.tokenProvider { textView.string.predicateTextProvider($0, $1) })
    } catch {
      NSLog("no highlighting: \(error)")
      return nil
    }
    super.init()
    stale.invalidationHandler = { [weak self] in
      self?.styler.invalidate($0)
      self?.styleVisibleText()
    }
    textView.textStorage!.delegate = self
    let clipView = textView.enclosingScrollView!.contentView
    for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
      NotificationCenter.default.addObserver(
        self, selector: #selector(styleVisibleText), name: name, object: clipView)
    }
    stale.invalidate(.all)
  }

  @objc private func styleVisibleText() {
    parse()
    guard let layoutManager = textView.layoutManager, let container = textView.textContainer
    else { return styler.validate() }  // TextKit 2.
    let glyphs = layoutManager.glyphRange(
      forBoundingRectWithoutAdditionalLayout: textView.visibleRect, in: container)
    styler.validate(
      .range(layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)))
  }

  /// What was edited since the last parse, as one edit.
  private var unparsed: (old: NSRange, delta: Int)?

  func textStorage(
    _: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions, range: NSRange,
    changeInLength delta: Int
  ) {
    guard mask.contains(.editedCharacters) else { return }
    let old = NSRange(location: range.location, length: range.length - delta)
    if let earlier = unparsed {
      let start = min(earlier.old.location, old.location)
      let end = max(earlier.old.upperBound + earlier.delta, old.upperBound) - earlier.delta
      unparsed = (NSRange(location: start, length: end - start), earlier.delta + delta)
    } else {
      unparsed = (old, delta)
      // Neon parses files up to 1 MB on the main thread, about 8 ms for 1 MB of Rust. Doing that
      // after the next screen refresh keeps it from holding up the character that was typed.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) { [weak self] in self?.parse() }
    }
  }

  private func parse() {
    guard let (old, delta) = unparsed else { return }
    unparsed = nil
    stale.beginBuffering()
    client.willChangeContent(in: old)
    client.didChangeContent(in: old, delta: delta)
    styler.didChangeContent(in: old, delta: delta)
    stale.endBuffering()
  }

  private static func color(for name: String) -> NSColor? {
    switch name.split(separator: ".").first {
    case "keyword": .systemPink
    case "string", "escape": .systemRed
    case "comment": .secondaryLabelColor
    case "number", "constant": .systemBlue
    case "type", "constructor": .systemTeal
    case "function": .systemPurple
    case "property", "attribute", "label": .systemBrown
    default: nil
    }
  }
}
