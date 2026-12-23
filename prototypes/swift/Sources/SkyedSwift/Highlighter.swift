import AppKit
import Neon
import SwiftTreeSitter
import TreeSitterJSON
import TreeSitterRust

@MainActor final class Highlighter {
  /// PLAN.md: highlighting switches off above 1 MB.
  private static let limit = 1_000_000
  private let highlighter: TextViewHighlighter

  init?(_ textView: NSTextView, extension fileExtension: String, bytes: Int) {
    guard bytes <= Self.limit else { return nil }
    do {
      let language: LanguageConfiguration
      switch fileExtension.lowercased() {
      case "json": language = try LanguageConfiguration(tree_sitter_json(), name: "JSON")
      case "rs": language = try LanguageConfiguration(tree_sitter_rust(), name: "Rust")
      default: return nil
      }
      highlighter = try TextViewHighlighter(
        textView: textView,
        configuration: .init(
          languageConfiguration: language,
          attributeProvider: { token in
            Self.color(for: token.name).map { [.foregroundColor: $0] } ?? [:]
          },
          locationTransformer: { _ in nil }))
      highlighter.observeEnclosingScrollView()
    } catch {
      NSLog("no highlighting: \(error)")
      return nil
    }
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
