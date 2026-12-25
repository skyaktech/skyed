import AppKit

/// Some text on screen in one color.
public struct ShownText: Codable, Equatable, Sendable, CustomStringConvertible {
  public var text: String
  /// The name of its color in the file. Nil for plain text, and for text outside the file.
  public var color: String?
  /// How much it differs from what is behind it, from 1 to 21, as WCAG 2 defines it.
  public var contrast: Double
  /// Red, green and blue, from 0 to 255.
  public var background: [UInt8]

  public var description: String {
    "“\(text)” in \(color ?? "no color") on \(background): \(contrast)"
  }
}

/// Switches between light and dark, as macOS does when someone changes it in System Settings, but
/// only for this copy of Skyed. This replaces what AppKit reads from macOS and not the appearance of
/// the app, so Skyed only changes if it follows macOS.
@MainActor func setMacOSAppearance(dark: Bool) throws {
  let proxy = Selector(("_systemAppearanceProxy"))
  guard NSAppearance.responds(to: proxy),
    let setting = NSAppearance.perform(proxy)?.takeUnretainedValue() as? NSObject,
    let getter = class_getInstanceMethod(type(of: setting), Selector(("effectiveAppearance")))
  else { throw DriverError(description: "AppKit reads the appearance of macOS in another way") }
  let new = NSAppearance(named: dark ? .darkAqua : .aqua)!
  let block: @convention(block) (NSObject) -> NSAppearance = { _ in new }
  setting.willChangeValue(forKey: "effectiveAppearance")
  method_setImplementation(getter, imp_implementationWithBlock(block))
  setting.didChangeValue(forKey: "effectiveAppearance")
}

extension NSWindow {
  /// All text below the title bar, measured in the pixels that Skyed draws. Has no buttons that
  /// can't be pressed, because those are gray on purpose.
  var texts: [ShownText] {
    let content = contentView!
    let picture = Picture(of: content)
    var texts: [ShownText] = []
    func add(_ text: String, _ color: String? = nil, in rect: NSRect, of view: NSView) {
      guard let (contrast, background) = picture.contrast(in: view.convert(rect, to: content))
      else { return }
      texts.append(
        ShownText(text: text, color: color, contrast: contrast, background: background))
    }
    for view in content.all where !view.isHiddenOrHasHiddenAncestor {
      switch view {
      case let button as NSButton where button.isEnabled:
        add(button.title, in: button.bounds.insetBy(dx: 4, dy: 4), of: button)
      case let field as NSTextField:
        let hint = field.placeholderAttributedString?.string ?? field.placeholderString ?? ""
        let text = field.stringValue.isEmpty ? hint : field.stringValue
        let border: CGFloat = field.isBezeled ? 4 : 0
        if !text.isEmpty { add(text, in: field.bounds.insetBy(dx: border, dy: border), of: field) }
      case let textView as NSTextView where !textView.isFieldEditor:
        for (text, color, rect) in textView.pieces { add(text, color, in: rect, of: textView) }
      default: break
      }
    }
    return texts
  }
}

/// What a view draws, with enough pixels that even thin lines have their full color.
@MainActor private struct Picture {
  private static let scale: CGFloat = 4
  private let image: NSBitmapImageRep
  private let isFlipped: Bool
  /// Where the view itself draws nothing, the window shows.
  private var window: [Double] = []

  init(of view: NSView) {
    let size = view.bounds.size
    image = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: Int(size.width * Self.scale),
      pixelsHigh: Int(size.height * Self.scale), bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
      .retagging(with: .sRGB)!
    image.size = size
    isFlipped = view.isFlipped
    view.cacheDisplay(in: view.bounds, to: image)
    view.effectiveAppearance.performAsCurrentDrawingAppearance {
      let color = view.window!.backgroundColor.usingColorSpace(.sRGB)!
      window = [color.redComponent, color.greenComponent, color.blueComponent]
    }
  }

  /// The background is the most common color. The text is the one that differs most from it. Where
  /// both mix, at the edge of a letter, the pixels are in between.
  func contrast(in rect: NSRect) -> (Double, background: [UInt8])? {
    var rect = rect
    if !isFlipped { rect.origin.y = image.size.height - rect.maxY }
    let columns = Int(rect.minX * Self.scale) + 1..<max(Int(rect.maxX * Self.scale), 1)
    let rows = Int(rect.minY * Self.scale)..<Int(rect.maxY * Self.scale)
    var counts: [[UInt8]: Int] = [:]
    for y in rows.clamped(to: 0..<image.pixelsHigh) {
      for x in columns.clamped(to: 0..<image.pixelsWide) {
        let pixel = image.bitmapData! + y * image.bytesPerRow + x * 4
        let clear = 255 - Double(pixel[3])
        let color = (0..<3).map { UInt8(min(Double(pixel[$0]) + clear * window[$0], 255)) }
        counts[color, default: 0] += 1
      }
    }
    guard let background = counts.max(by: { $0.value < $1.value })?.key else { return nil }
    let behind = Self.luminance(background)
    let contrasts = counts.keys.map {
      let text = Self.luminance($0)
      return (max(text, behind) + 0.05) / (min(text, behind) + 0.05)
    }
    return (contrasts.max()!, background)
  }

  /// As WCAG 2 defines it.
  private static func luminance(_ color: [UInt8]) -> Double {
    let parts = color.map {
      let part = Double($0) / 255
      return part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
  }
}
