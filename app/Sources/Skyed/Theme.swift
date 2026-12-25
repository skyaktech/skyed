import AppKit
import SkyedCore

/// The colors of the text, for light and dark. Plain text and backgrounds have the colors of macOS.
///
/// All have a contrast of at least 4.5:1, not only on the page but also on the gray of a selection
/// that doesn't have the focus, such as a match while the find bar has it.
@MainActor enum Theme {
  static let keyword = color("keyword", light: 0xB0145A, dark: 0xFF9DBB)
  static let type = color("type", light: 0x09686F, dark: 0x2FD0DC)
  static let function = color("function", light: 0x8E1FB0, dark: 0xECA0FA)
  static let property = color("property", light: 0x85522C, dark: 0xDDB391)
  static let string = color("string", light: 0x2B6B1F, dark: 0xA2D487)
  static let number = color("number", light: 0x0E5CAD, dark: 0x7CC2FF)
  static let emphasis = color("emphasis", light: 0x4B3EDC, dark: 0xB9B3FF)
  /// For comments, line numbers and hints. The one of macOS only has 3.9:1.
  static let secondary = color("secondary", light: 0x5C5C5C, dark: 0xB9B9B9)
  /// Behind the white text of macOS. Its own accent color only has 4.0:1, and can be any other.
  static let pushedButton = color("pushedButton", light: 0x0E5CAD, dark: 0x0E5CAD)

  /// macOS asks for the color again whenever it draws, so this follows light and dark mode.
  private static func color(_ name: String, light: Int, dark: Int) -> NSColor {
    let (light, dark) = (color(light), color(dark))
    return NSColor(name: name) {
      $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
    }
  }

  private static func color(_ rgb: Int) -> NSColor {
    let parts = [16, 8, 0].map { CGFloat(rgb >> $0 & 0xFF) / 255 }
    return NSColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: 1)
  }
}

extension Highlighter.Token.Kind {
  @MainActor var color: NSColor {
    switch self {
    case .keyword, .tag: Theme.keyword
    case .type: Theme.type
    case .function, .heading: Theme.function
    case .property, .attribute: Theme.property
    case .string, .escape, .code: Theme.string
    case .number, .constant, .link: Theme.number
    case .emphasis, .strong: Theme.emphasis
    case .comment, .markup: Theme.secondary
    }
  }
}
