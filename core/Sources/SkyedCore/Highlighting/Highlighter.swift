import Foundation
import SwiftTreeSitter

/// Finds what to color in one text. It works on its own thread, so typing never waits for it.
///
/// Positions count UTF-16 units, as `NSString` and AppKit do.
public actor Highlighter {
  /// PLAN.md: above this many bytes, parsing takes too much memory. Counted as UTF-8.
  public static let limit = 1_000_000

  /// A part of the text that isn't plain. Tokens are in order and never overlap.
  public struct Token: Equatable, Sendable {
    /// The names after `@` in Queries/ are these.
    public enum Kind: String, CaseIterable, Sendable {
      case keyword, type, function, property, string, escape, number, constant, comment
      case attribute, tag, heading, emphasis, strong, link, code
      /// The symbols that format Markdown.
      case markup
    }

    public let range: Range<Int>
    public let kind: Kind

    public init(range: Range<Int>, kind: Kind) {
      self.range = range
      self.kind = kind
    }
  }

  private let executor: LargeStackExecutor
  public nonisolated var unownedExecutor: UnownedSerialExecutor {
    executor.asUnownedSerialExecutor()
  }

  private let type: FileType
  /// Nil once it has grown past the limit.
  private var text: [UInt16]?
  private var tree: MutableTree?
  private var needsParsing = true

  /// Nil if the text is above the limit. Parsing starts when tokens are first asked for.
  public init?(_ text: String, type: FileType) {
    guard text.utf16.count <= Self.limit, text.utf8.count <= Self.limit else { return nil }
    // Not before the check, or its thread would never stop.
    executor = LargeStackExecutor()
    self.text = Array(text.utf16)
    self.type = type
  }

  deinit { executor.stop() }

  /// Call this for every edit, in order. If the text grows past the limit, highlighting stops for
  /// good. To start again, make a new `Highlighter`.
  public func replace(_ range: Range<Int>, with new: String) {
    guard text != nil else { return }
    let start = point(at: range.lowerBound, in: text!)
    let oldEnd = point(at: range.upperBound, in: text!)
    text!.replaceSubrange(range, with: new.utf16)
    guard !isTooLarge(text!) else {
      text = nil
      tree = nil
      return
    }
    let end = range.lowerBound + new.utf16.count
    tree?.edit(
      InputEdit(
        startByte: range.lowerBound * 2, oldEndByte: range.upperBound * 2, newEndByte: end * 2,
        startPoint: start, oldEndPoint: oldEnd, newEndPoint: point(at: end, in: text!)))
    needsParsing = true
  }

  /// The tokens in this part of the text, cut off at its ends. Nil if highlighting has stopped.
  public func tokens(in range: Range<Int>) -> [Token]? {
    guard let text else { return nil }
    let grammar = Grammar.of(type)
    if needsParsing {
      tree = parse(text, as: grammar.language, reusing: tree)
      needsParsing = false
    }
    var painter = Painter(text: text, range: range.clamped(to: 0..<text.count))
    painter.paint(tree, as: grammar)
    return painter.tokens
  }
}

/// Paints over a part of the text again and again, so that the last kind wins.
private struct Painter {
  private let text: [UInt16]
  private let range: Range<Int>
  private var kinds: [Highlighter.Token.Kind?]

  init(text: [UInt16], range: Range<Int>) {
    self.text = text
    self.range = range
    kinds = Array(repeating: nil, count: range.count)
  }

  var tokens: [Highlighter.Token] {
    var tokens: [Highlighter.Token] = []
    var start = 0
    for end in 1..<kinds.count + 1 where end == kinds.count || kinds[end] != kinds[start] {
      if let kind = kinds[start] {
        let first = range.lowerBound + start
        tokens.append(.init(range: first..<range.lowerBound + end, kind: kind))
      }
      start = end
    }
    return tokens
  }

  /// Code inside other code, such as a script in HTML, is parsed on its own and painted on top.
  /// It isn't kept between calls, so it can't get out of step with the text.
  mutating func paint(
    _ tree: MutableTree?, as grammar: Grammar, in pieces: [TSRange]? = nil, depth: Int = 0
  ) {
    guard let tree else { return }
    let cursor = grammar.query.execute(in: tree)
    cursor.setRange(NSRange(range))
    let context = Predicate.Context(textProvider: { [text] range, _ in
      String(decoding: text[range.lowerBound..<range.upperBound], as: UTF16.self)
    })
    var captures: [QueryCapture] = []
    var inner: [(node: Node, grammar: Grammar)] = []
    for match in cursor where match.allowed(in: context) {
      for capture in match.captures {
        let names = capture.nameComponents
        guard names[0] == "inject" else {
          captures.append(capture)
          continue
        }
        let name = names.count > 1 ? names[1] : match.captures(named: "language").first.map(string)
        if let name, let grammar = Grammar(named: name) { inner.append((capture.node, grammar)) }
      }
    }
    // What is inside goes on top. For the same text, the pattern further down in the query wins.
    let parts = pieces?.map { $0.units.clamped(to: range) }.filter { !$0.isEmpty } ?? [range]
    captures.sort {
      ($0.range.location, -$0.range.length, $0.patternIndex)
        < ($1.range.location, -$1.range.length, $1.patternIndex)
    }
    for capture in captures where capture.nameComponents[0] != "language" {
      let kind = Highlighter.Token.Kind(rawValue: capture.nameComponents[0])
      for part in parts {
        for index in Range(capture.range)!.clamped(to: part) {
          kinds[index - range.lowerBound] = kind
        }
      }
    }
    // Markdown can be inside Markdown any number of times.
    guard depth < 3 else { return }
    for (node, grammar) in inner where Range(node.range)!.overlaps(range) {
      // The time for a paragraph can grow with the square of its length.
      if grammar.isMarkdownInline && node.range.length > 10_000 { continue }
      var own = node.ownRanges
      if let pieces { own = own.flatMap { range in pieces.compactMap(range.intersection) } }
      if own.count > 1_000 {
        // The parser gets very slow. This many are only in huge quotes, so what is in view will do.
        own = Array(own.filter { $0.units.overlaps(range) }.prefix(1_000))
      }
      // To the parser, no ranges means the whole text.
      guard !own.isEmpty else { continue }
      paint(parse(text, as: grammar.language, in: own), as: grammar, in: own, depth: depth + 1)
    }
  }

  private func string(_ capture: QueryCapture) -> String {
    String(decoding: text[Range(capture.range)!], as: UTF16.self)
  }
}

extension Grammar {
  /// The name comes from a query, or from after the ``` in Markdown.
  fileprivate init?(named name: String) {
    if name == "markdown-inline" {
      self = .markdownInline
      return
    }
    // Rust's documentation has names such as `rust,ignore`.
    let name = name.prefix { $0.isLetter }.lowercased()
    guard let type = FileType(rawValue: name) ?? FileType(fileExtension: name) else { return nil }
    self = .of(type)
  }
}

extension TSRange {
  fileprivate var units: Range<Int> { Range(bytes.range)! }

  fileprivate func intersection(_ other: TSRange) -> TSRange? {
    let start = bytes.lowerBound > other.bytes.lowerBound ? self : other
    let end = bytes.upperBound < other.bytes.upperBound ? self : other
    guard start.bytes.lowerBound < end.bytes.upperBound else { return nil }
    return TSRange(
      points: start.points.lowerBound..<end.points.upperBound,
      bytes: start.bytes.lowerBound..<end.bytes.upperBound)
  }
}

extension Node {
  /// Everything but the named children. In Markdown, those are the `>` before each quoted line.
  fileprivate var ownRanges: [TSRange] {
    var ranges: [TSRange] = []
    var start = (point: pointRange.lowerBound, byte: byteRange.lowerBound)
    func add(until point: Point, _ byte: UInt32) {
      guard start.byte < byte else { return }
      ranges.append(TSRange(points: start.point..<point, bytes: start.byte..<byte))
    }
    let cursor = treeCursor
    var hasChild = cursor.goToFirstChild()
    while hasChild, let child = cursor.currentNode {
      if child.isNamed {
        add(until: child.pointRange.lowerBound, child.byteRange.lowerBound)
        start = (child.pointRange.upperBound, child.byteRange.upperBound)
      }
      hasChild = cursor.gotoNextSibling()
    }
    add(until: pointRange.upperBound, byteRange.upperBound)
    return ranges
  }
}

private func parse(
  _ text: [UInt16], as language: Language, reusing old: MutableTree? = nil,
  in ranges: [TSRange] = []
) -> MutableTree? {
  let parser = Parser()
  // Only fails for a parser made for another version of tree-sitter, which every test would notice.
  try! parser.setLanguage(language)
  if !ranges.isEmpty { parser.includedRanges = ranges }
  return parser.parse(tree: old) { byte, _ in
    let rest = text[min(byte / 2, text.count)...]
    return rest.prefix(4096).withUnsafeBytes { Data($0) }
  }
}

/// Tree-sitter wants the row, and the column in bytes.
private func point(at position: Int, in text: [UInt16]) -> Point {
  let newline = UInt16(UInt8(ascii: "\n"))
  var row = 0
  var start = 0
  for index in 0..<position where text[index] == newline {
    row += 1
    start = index + 1
  }
  return Point(row: row, column: (position - start) * 2)
}

private func isTooLarge(_ text: [UInt16]) -> Bool {
  // A unit takes at most three bytes, so this is quick for most files.
  text.count * 3 > Highlighter.limit
    && (text.count > Highlighter.limit
      || String(decoding: text, as: UTF16.self).utf8.count > Highlighter.limit)
}
