import Foundation

/// A pattern that finds plain text, however its accents are stored: é is one character or an e and
/// an accent. `NSString` can search like this too, but it misses some matches and finds
/// some that aren't there.
func pattern(forPlainText query: String) -> String {
  query.map { character in
    let forms = forms(of: character).map { NSRegularExpression.escapedPattern(for: String($0)) }
    return forms.count == 1 ? forms[0] : "(?:" + forms.joined(separator: "|") + ")"
  }.joined()
}

private func forms(of character: Character) -> [String.UnicodeScalarView] {
  let typed = String(character).unicodeScalars
  if character.isASCII { return [typed] }
  let separate = String(character).decomposedStringWithCanonicalMapping.unicodeScalars
  var forms = [typed]
  for order in orders(of: Array(separate)) {
    // Any number of the marks can be combined with the letter: ệ, ẹ + ^, ê + dot, e + ^ + dot.
    for count in 1...order.count {
      let combined = String(String.UnicodeScalarView(order[..<count]))
        .precomposedStringWithCanonicalMapping
      let same =
        [combined.unicodeScalars] + sameCharacters[combined, default: []].map { .init([$0]) }
      for form in same.map({ $0 + order[count...] })
      where !forms.contains(where: { $0.elementsEqual(form) }) {
        forms.append(form)
      }
    }
  }
  return forms
}

/// Characters that Unicode has for a second time, such as the Å that means ångström, or that it
/// never combines. `String` sees them as the same text, so any form of the text finds them here.
private let sameCharacters: [String: [Unicode.Scalar]] = {
  var same: [String: [Unicode.Scalar]] = [:]
  // There are none after the last one, which is a Chinese character.
  for scalar in (0x300...0x2FA1D).lazy.compactMap(Unicode.Scalar.init) {
    let text = String(scalar)
    if !text.precomposedStringWithCanonicalMapping.unicodeScalars.elementsEqual([scalar]) {
      same[text, default: []].append(scalar)
    }
  }
  return same
}()

/// Marks in different places, such as above and below the letter, can be stored in any order.
private func orders(of scalars: [Unicode.Scalar]) -> [[Unicode.Scalar]] {
  // No language needs more marks than this, and every one multiplies the number of orders.
  guard scalars.count > 1, scalars.count <= 6 else { return [scalars] }
  return scalars.indices.filter { index in
    let place = scalars[index].properties.canonicalCombiningClass
    return index == 0
      || place != .notReordered
        && scalars[..<index].allSatisfy {
          ![place, .notReordered].contains($0.properties.canonicalCombiningClass)
        }
  }.flatMap { index in
    var rest = scalars
    let first = rest.remove(at: index)
    return orders(of: rest).map { [first] + $0 }
  }
}

extension String {
  /// False if the range starts or ends inside a character, such as at one person of a family emoji.
  /// `units` is the same text.
  func isWholeCharacters(_ range: NSRange, units: NSString) -> Bool {
    isCharacterBoundary(range.lowerBound, units: units)
      && isCharacterBoundary(range.upperBound, units: units)
  }

  /// The end of the character that this position is in.
  func endOfCharacter(at position: Int) -> Int {
    let position = utf16.index(startIndex, offsetBy: position)
    return utf16.distance(from: startIndex, to: index(after: position))
  }

  private func isCharacterBoundary(_ position: Int, units: NSString) -> Bool {
    if position == 0 || position == units.length { return true }
    // Characters below the first accent never join. Swift joins \r\n, but both can be searched for.
    if units.character(at: position - 1) < 0x300, units.character(at: position) < 0x300 {
      return true
    }
    return String.Index(utf16.index(startIndex, offsetBy: position), within: self) != nil
  }
}
