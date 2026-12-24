import Foundation

/// What to put in place of a match.
///
/// Foundation can do this too, but it turns `\n` into an n, and `$2` into nothing if there is no
/// group 2.
struct ReplacementTemplate {
  private enum Part {
    case text(String)
    case group(Int)
  }

  private var parts: [Part] = []

  init(literal: String) {
    parts = [.text(literal)]
  }

  /// Throws `SearchError.missingGroup` if it refers to a group that isn't in the pattern.
  init(_ template: String, groupCount: Int) throws {
    // Scalars, because an accent can follow a digit or a backslash.
    var rest = Substring(template).unicodeScalars
    var text = String.UnicodeScalarView()
    while let scalar = rest.popFirst() {
      if scalar == "\\", let escaped = rest.popFirst() {
        switch escaped {
        case "n": text.append("\n")
        case "r": text.append("\r")
        case "t": text.append("\t")
        default: text.append(escaped)
        }
      } else if scalar == "$", var group = rest.first.flatMap(digit) {
        guard group <= groupCount else {
          throw SearchError.missingGroup(group, available: groupCount)
        }
        rest.removeFirst()
        // `$12` is group 12 if there is one. If not, it is group 1 and a 2.
        while let next = rest.first.flatMap(digit), group * 10 + next <= groupCount {
          group = group * 10 + next
          rest.removeFirst()
        }
        parts += [.text(String(text)), .group(group)]
        text = .init()
      } else {
        text.append(scalar)
      }
    }
    parts.append(.text(String(text)))
  }

  func text(for match: NSTextCheckingResult, in text: NSString) -> String {
    let new = NSMutableString()  // `String` would repair damaged text when it joins the parts.
    for part in parts {
      switch part {
      case .text(let text): new.append(text)
      case .group(let group):
        // A group that took no part in the match has no range.
        let range = match.range(at: group)
        if range.location != NSNotFound { new.append(text.substring(with: range)) }
      }
    }
    return new as String
  }
}

private func digit(_ scalar: Unicode.Scalar) -> Int? {
  ("0"..."9").contains(scalar) ? Int(scalar.value) - 0x30 : nil
}
