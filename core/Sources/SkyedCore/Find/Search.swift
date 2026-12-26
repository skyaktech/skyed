import Foundation

/// Finds and replaces plain text or a regular expression.
///
/// Positions count UTF-16 units, as `NSString` and AppKit do. A search stops when its task is
/// cancelled and throws `CancellationError`, so run slow ones in a task of their own. It almost
/// always stops at once, but a pattern like `(a+)\1b` in a line of 100,000 a's needs seconds, so
/// don't let a window wait for it.
public struct Search: Sendable {
  /// One edit that replaces every match, so that one undo brings them all back.
  public struct Replacement: Equatable, Sendable {
    /// From the start of the first match to the end of the last one.
    public let range: Range<Int>
    public let text: String
    /// How many matches were replaced.
    public let count: Int
  }

  /// Nil if there is nothing to look for.
  private let regex: NSRegularExpression?
  private let isRegex: Bool

  /// Throws `SearchError.badPattern` if `query` isn't a valid regular expression.
  public init(_ query: String, isRegex: Bool = false, matchesCase: Bool = false) throws {
    self.isRegex = isRegex
    var options: NSRegularExpression.Options = .anchorsMatchLines
    if !matchesCase { options.insert(.caseInsensitive) }
    let pattern = isRegex ? query : pattern(forPlainText: query)
    do {
      regex = query.isEmpty ? nil : try NSRegularExpression(pattern: pattern, options: options)
    } catch {
      throw SearchError.badPattern(explainBadPattern(pattern))
    }
  }

  public func matches(in text: String) throws -> [Range<Int>] {
    var matches: [Range<Int>] = []
    try forEachMatch(in: text) {
      matches.append($0.range.lowerBound..<$0.range.upperBound)
      return true
    }
    return matches
  }

  /// The text to put in place of one match. In a regular expression's replacement, `$1` is the
  /// first group and `$0` the whole match; `\n`, `\r`, `\t`, `\\` and `\$` work too.
  ///
  /// Nil if there is no match at exactly this range, for example because the text has changed.
  public func replacement(
    for match: Range<Int>, in text: String, with replacement: String
  ) throws -> String? {
    let template = try template(replacement)
    let units = text as NSString
    guard match.lowerBound >= 0, match.upperBound <= units.length,
      !units.isInsidePair(match.lowerBound)
    else { return nil }
    // Starting at the match is fast. But `NSRegularExpression` misses a few matches unless it starts
    // where `matches` did, such as the last one of `a*\b` in "a-a". And `\G` is where the last match
    // ended, or where the search started.
    let needsStart = isRegex && regex?.pattern.contains("\\G") == true
    var new: String?
    for start in needsStart ? [0] : [match.lowerBound, 0] where new == nil {
      try forEachMatch(in: text, from: start) {
        if $0.range == NSRange(match) { new = template.text(for: $0, in: units) }
        return $0.range.location < match.lowerBound
      }
    }
    return new
  }

  /// Nil if there are no matches. See `replacement(for:in:with:)` for what `replacement` can have.
  public func replaceAll(in text: String, with replacement: String) throws -> Replacement? {
    let template = try template(replacement)
    let units = text as NSString
    let new = NSMutableString()
    var range: Range<Int>?
    var count = 0
    try forEachMatch(in: text) {
      if let end = range?.upperBound {
        let between = NSRange(location: end, length: $0.range.location - end)
        new.append(units.substring(with: between))
      }
      new.append(template.text(for: $0, in: units))
      range = (range?.lowerBound ?? $0.range.lowerBound)..<$0.range.upperBound
      count += 1
      return true
    }
    return range.map { Replacement(range: $0, text: new as String, count: count) }
  }

  private func template(_ replacement: String) throws -> ReplacementTemplate {
    guard isRegex, let regex else { return ReplacementTemplate(literal: replacement) }
    return try ReplacementTemplate(replacement, groupCount: regex.numberOfCaptureGroups)
  }

  /// Goes through the matches in order until `body` returns false.
  private func forEachMatch(
    in text: String, from start: Int = 0, do body: (NSTextCheckingResult) -> Bool
  ) throws {
    try Task.checkCancellation()
    guard let regex else { return }
    if isRegex { return try regex.forEachMatch(in: text, from: start, do: body) }

    let units = text as NSString
    var next: Int? = start
    var end = 0  // Of the last character that has only a part of a match.
    while let start = next {
      next = nil
      try regex.forEachMatch(in: text, from: start) { match in
        if match.range.location >= end {
          if text.isWholeCharacters(match.range, units: units) { return body(match) }
          end = text.endOfCharacter(at: match.range.location)
        }
        // There can be a real match that starts inside this one.
        if end < match.range.upperBound { next = end }
        return next == nil
      }
    }
  }
}

extension NSString {
  /// True between the two halves of an emoji or another character that takes two units.
  fileprivate func isInsidePair(_ position: Int) -> Bool {
    position > 0 && position < length && UTF16.isLeadSurrogate(character(at: position - 1))
      && UTF16.isTrailSurrogate(character(at: position))
  }
}

extension NSRegularExpression {
  fileprivate func forEachMatch(
    in text: String, from start: Int, do body: (NSTextCheckingResult) -> Bool
  ) throws {
    var error: (any Error)?
    enumerateMatches(
      in: text,
      // The last two let the pattern see what is before `start`.
      options: [
        .reportProgress, .reportCompletion, .withTransparentBounds, .withoutAnchoringBounds,
      ],
      range: NSRange(start..<(text as NSString).length)
    ) { match, flags, stop in
      if Task.isCancelled {
        error = CancellationError()
      } else if flags.contains(.internalError) {
        error = SearchError.tooComplex
      } else if let match, !body(match) {
        stop.pointee = true
      }
      if error != nil { stop.pointee = true }
    }
    if let error { throw error }
  }
}
