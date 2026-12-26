import AppKit
import ApplicationServices

/// Something in a window that VoiceOver can go to.
public struct Element: Codable, Equatable, Sendable {
  public var role: String
  /// What VoiceOver calls it.
  public var name: String
  /// Empty for the text of the file, because it can be long.
  public var value: String
}

/// What VoiceOver gets when it reads the line with the cursor.
public struct SpokenLine: Codable, Equatable, Sendable {
  /// Counts from 1.
  public var number: Int
  public var text: String

  public init(number: Int, text: String) { (self.number, self.text) = (number, text) }
}

/// Asks Skyed what VoiceOver asks. An app may do that with itself, without the Accessibility
/// permission.
@MainActor enum VoiceOver {
  private static let app = AXUIElementCreateApplication(getpid())

  private static func value(_ name: String, of element: AXUIElement) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return value
  }

  private static func value(
    _ name: String, of element: AXUIElement, for parameter: CFTypeRef
  ) throws -> CFTypeRef {
    var value: CFTypeRef?
    let error = AXUIElementCopyParameterizedAttributeValue(
      element, name as CFString, parameter, &value)
    guard error == .success, let value else {
      throw DriverError(description: "\(name) of \(parameter) gives error \(error.rawValue)")
    }
    return value
  }

  private static func children(of element: AXUIElement) -> [AXUIElement] {
    value(kAXChildrenAttribute, of: element) as? [AXUIElement] ?? []
  }

  private static func role(of element: AXUIElement) -> String {
    value(kAXRoleAttribute, of: element) as? String ?? ""
  }

  private static func inside(_ element: AXUIElement) -> [AXUIElement] {
    [element] + children(of: element).flatMap(inside)
  }

  /// Everything in the frontmost window, or in the sheet on top of it.
  private static func elements(inWindow title: String) throws -> [AXUIElement] {
    let window = children(of: app).first {
      // A read-only file has that in the title too.
      role(of: $0) == kAXWindowRole
        && (value(kAXTitleAttribute, of: $0) as? String)?.hasPrefix(title) == true
    }
    guard let window else { throw DriverError(description: "VoiceOver finds no window \(title)") }
    return inside(children(of: window).first { role(of: $0) == kAXSheetRole } ?? window)
  }

  static func elements(inWindow title: String) throws -> [Element] {
    try elements(inWindow: title).map { element in
      let role = role(of: element)
      // AppKit gives the title of a button that way, and what `setAccessibilityLabel` sets this way.
      let names =
        [kAXDescriptionAttribute, kAXTitleAttribute]
        .compactMap { value($0, of: element) as? String }
        // The red, yellow and green buttons only have this.
        + [value(kAXSubroleAttribute, of: element) as? String].compactMap(\.self)
      let content = role == kAXTextAreaRole ? nil : value(kAXValueAttribute, of: element)
      return Element(
        role: role, name: names.first { !$0.isEmpty } ?? "", value: content.map { "\($0)" } ?? "")
    }
  }

  static func lineWithCursor(inWindow title: String) throws -> SpokenLine {
    let all: [AXUIElement] = try elements(inWindow: title)
    guard let text = all.first(where: { role(of: $0) == kAXTextAreaRole }),
      let selection = value(kAXSelectedTextRangeAttribute, of: text)
    else { throw DriverError(description: "VoiceOver finds no text") }
    var cursor = CFRange()
    AXValueGetValue(selection as! AXValue, .cfRange, &cursor)
    let line = try value(
      kAXLineForIndexParameterizedAttribute, of: text, for: cursor.location as CFNumber)
    guard value(kAXInsertionPointLineNumberAttribute, of: text) as? Int == line as? Int else {
      throw DriverError(description: "VoiceOver gets two different lines")
    }
    let range = try value(kAXRangeForLineParameterizedAttribute, of: text, for: line)
    let string = try value(kAXStringForRangeParameterizedAttribute, of: text, for: range)
    return SpokenLine(number: line as! Int + 1, text: string as! String)
  }

  // MARK: Announcements

  static var announcements: [String] = []
}

/// `DriverLoader` calls this for every notification that Skyed sends to VoiceOver.
@_cdecl("skyed_notify_voice_over")
public func notifyVoiceOver(_ info: NSDictionary) {
  let text = info[NSAccessibility.NotificationUserInfoKey.announcement] as? String
  if let text { MainActor.assumeIsolated { VoiceOver.announcements.append(text) } }
}
