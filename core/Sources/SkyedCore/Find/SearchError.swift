import Foundation
import ICU

public enum SearchError: LocalizedError, Equatable {
  /// The text says what is wrong with the regular expression.
  case badPattern(String)
  /// The replacement has `$` and this number, but the pattern has fewer groups.
  case missingGroup(Int, available: Int)
  /// The search needed too much memory, so there could be more matches than it found.
  case tooComplex

  public var errorDescription: String? {
    switch self {
    case .badPattern(let explanation): explanation
    case .missingGroup(let group, 0):
      "There is no group \(group). Put parentheses around a part of the pattern to make one."
    case .missingGroup(let group, let available):
      "There is no group \(group). The last one is $\(available)."
    case .tooComplex: "This pattern is too complex for this text."
    }
  }
}

/// `NSRegularExpression` only says that a pattern is invalid. ICU, the part of macOS that it uses,
/// also knows why and where.
func explainBadPattern(_ pattern: String) -> String {
  let units = Array(pattern.utf16)
  var place = UParseError()
  var status = U_ZERO_ERROR
  uregex_close(uregex_open(units, Int32(units.count), 0, &place, &status))
  let problem =
    switch status {
    case U_REGEX_MISMATCHED_PAREN: "Parentheses don't match"
    case U_REGEX_MISSING_CLOSE_BRACKET: "“[” has no closing “]”"
    case U_REGEX_BAD_ESCAPE_SEQUENCE: "Unfinished or unknown “\\” escape"
    case U_REGEX_BAD_INTERVAL, U_REGEX_MAX_LT_MIN, U_REGEX_NUMBER_TOO_BIG:
      "Invalid repeat count in “{}”"
    case U_REGEX_PROPERTY_SYNTAX: "Unknown character class"
    case U_REGEX_INVALID_BACK_REF: "This refers to a group that doesn't exist"
    case U_REGEX_INVALID_CAPTURE_GROUP_NAME: "Invalid or unknown group name"
    case U_REGEX_LOOK_BEHIND_LIMIT: "Text before a match, in “(?<=”, needs a limited length"
    case U_REGEX_INVALID_RANGE: "This range is unfinished or in the wrong order"
    default: "This isn't a valid regular expression"
    }
  // ICU counts scalars from the start of the line. Not every error has a place.
  guard place.line == 1, place.offset > 0 else { return problem + "." }
  let character = String(pattern.unicodeScalars.prefix(Int(place.offset))).count
  return "\(problem), at character \(character)."
}
