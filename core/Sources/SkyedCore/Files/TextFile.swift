import Foundation

/// A text file as it was loaded.
public struct TextFile: Sendable {
  public enum Access: Equatable, Sendable {
    /// Save with this encoding.
    case editable(TextEncoding)
    /// Saving could damage the file, so there is no encoding to save it with.
    case readOnly(warning: String)
  }

  /// Everything after the byte order mark. Line endings are as they are in the file.
  public let text: String
  public let access: Access
  /// Pass this to `save`, so that it doesn't overwrite what another app saved in the meantime.
  public let version: FileVersion

  /// Reads the whole file at once. A mapped file would crash Skyed if another app shortened it.
  public init(contentsOf url: URL) throws {
    try self.init(contentsOf: url, beforeReading: {})
  }

  /// `beforeReading` lets the tests change the file at the worst moment.
  init(contentsOf url: URL, beforeReading: () throws -> Void) throws {
    // The version goes first. If the file changes while it is read, saving notices.
    let version = try FileVersion(of: url)
    try beforeReading()
    try self.init(Data(contentsOf: url), version: version)
  }

  /// Throws `BinaryFileError` if this isn't text.
  public init(_ data: Data, version: FileVersion = .missing) throws {
    self.version = version
    (text, access) = try data.withUnsafeBytes { bytes in
      // UTF-32's mark can start with UTF-16's, so it goes first.
      if let text = try decodeUTF32(bytes) { return (text, readOnly) }
      let marked: [TextEncoding] = [.utf8WithBOM, .utf16LittleEndian, .utf16BigEndian]
      for encoding in marked where bytes.starts(with: encoding.byteOrderMark) {
        return try decode(bytes.skipping(encoding.byteOrderMark.count), as: encoding)
      }
      if let text = decodeUnmarkedUTF16(bytes) { return (text, readOnly) }
      if bytes.has(0) { throw BinaryFileError() }
      if !(bytes.has(0x1B) && isISO2022(data)), let text = String(validating: bytes, as: UTF8.self)
      {
        return (text, .editable(.utf8))
      }
      // Old text can have a few control characters, such as colors in chat logs. In compressed
      // data they are about 9% of the bytes.
      if bytes.count(where: isControl) * 20 > bytes.count { throw BinaryFileError() }
      return (guess(data), readOnly)
    }
  }
}

public struct BinaryFileError: LocalizedError, Equatable {
  public init() {}
  public var errorDescription: String? { "This is a binary file. Skyed only opens text." }
}

private let readOnly = TextFile.Access.readOnly(
  warning: "This file is damaged or isn't UTF-8 or UTF-16, so it is open read-only.")

/// Decodes a file that names its encoding. Damaged text is repaired to show it, but is read-only.
private func decode(
  _ bytes: UnsafeRawBufferPointer, as encoding: TextEncoding
) throws -> (String, TextFile.Access) {
  let valid: String?
  let repaired: () -> String
  switch encoding {
  case .utf8, .utf8WithBOM:
    if bytes.has(0) { throw BinaryFileError() }
    valid = String(validating: bytes, as: UTF8.self)
    repaired = { String(decoding: bytes, as: UTF8.self) }
  case .utf16LittleEndian, .utf16BigEndian:
    let units = utf16Units(bytes, bigEndian: encoding == .utf16BigEndian)
    if units.contains(0) { throw BinaryFileError() }
    valid = String(validating: units, as: UTF16.self)
    repaired = { String(decoding: units, as: UTF16.self) }
  }
  return valid.map { ($0, .editable(encoding)) } ?? (repaired(), readOnly)
}

/// Nil if this isn't valid UTF-32 with a byte order mark.
private func decodeUTF32(_ bytes: UnsafeRawBufferPointer) throws -> String? {
  let bigEndian = bytes.starts(with: [0, 0, 0xFE, 0xFF])
  guard bigEndian || bytes.starts(with: [0xFF, 0xFE, 0, 0]) else { return nil }
  let units: [UInt32] = units(bytes.skipping(4), bigEndian: bigEndian, incomplete: .max)
  if units.contains(0) { throw BinaryFileError() }
  return String(validating: units, as: UTF32.self)
}

/// Finds UTF-16 without a byte order mark. Text almost always has spaces or line breaks, and they
/// are only in ASCII's range if the bytes are read in the right order.
private func decodeUnmarkedUTF16(_ bytes: UnsafeRawBufferPointer) -> String? {
  guard bytes.has(0) else { return nil }
  let orders = [false, true].map { utf16Units(bytes, bigEndian: $0) }
    .map { units in (units: units, ascii: units.count { $0 < 0x80 }) }
  let (units, ascii) = orders[0].ascii >= orders[1].ascii ? orders[0] : orders[1]
  guard ascii > 0, !units.contains(where: { $0 < 0x80 && isControl(UInt8($0)) }),
    ascii * 2 >= units.count || !isASCIIWithZeros(bytes),
    let text = String(validating: units, as: UTF16.self),
    !text.unicodeScalars.prefix(1 << 16).contains(where: {
      $0.properties.generalCategory == .unassigned
    })
  else { return nil }
  return text
}

/// Other text with a stray zero byte in it could pass for UTF-16 in Chinese.
private func isASCIIWithZeros(_ bytes: UnsafeRawBufferPointer) -> Bool {
  bytes.allSatisfy { $0 == 0 || $0 < 0x80 && !isControl($0) }
}

/// Older Japanese and Korean e-mail encodings use only ASCII bytes, so they pass for UTF-8.
/// These codes switch the alphabet.
private func isISO2022(_ data: Data) -> Bool {
  ["\u{1B}$B", "\u{1B}$@", "\u{1B}$)C"].contains { data.range(of: Data($0.utf8)) != nil }
}

/// Control characters that are rare in text. Tab, line breaks, bell, backspace and escape aren't.
private func isControl(_ byte: UInt8) -> Bool {
  switch byte {
  case 0x00...0x06, 0x0E...0x1A, 0x1C...0x1F: true
  default: false
  }
}

/// Text in an older encoding, such as Windows-1252 or Shift JIS. No file says which, so macOS
/// guesses. If it can't, or the text is damaged, whatever isn't UTF-8 shows as �.
private func guess(_ data: Data) -> String {
  let encoding = NSString.stringEncoding(
    for: sample(data), encodingOptions: nil, convertedString: nil, usedLossyConversion: nil)
  let text = encoding == 0 ? nil : String(data: data, encoding: .init(rawValue: encoding))
  return text ?? String(decoding: data, as: UTF8.self)
}

/// A part that is enough to guess from, because macOS needs over a minute for 100 MB. It starts at
/// the first character outside ASCII. If it ends inside one, the guess is still right.
private func sample(_ data: Data) -> Data {
  let size = 1 << 16
  return data.count > size ? data.drop { $0 < 0x80 && $0 != 0x1B }.prefix(size) : data
}

/// Half a unit at the end becomes half a character pair, which is just as invalid.
private func utf16Units(_ bytes: UnsafeRawBufferPointer, bigEndian: Bool) -> [UInt16] {
  units(bytes, bigEndian: bigEndian, incomplete: 0xD800)
}

private func units<Unit: FixedWidthInteger>(
  _ bytes: UnsafeRawBufferPointer, bigEndian: Bool, incomplete: Unit
) -> [Unit] {
  let size = MemoryLayout<Unit>.size
  var units = (0..<bytes.count / size).map {
    let unit = bytes.loadUnaligned(fromByteOffset: $0 * size, as: Unit.self)
    return bigEndian ? Unit(bigEndian: unit) : Unit(littleEndian: unit)
  }
  if bytes.count % size != 0 { units.append(incomplete) }
  return units
}

extension UnsafeRawBufferPointer {
  /// Much faster than `contains`.
  fileprivate func has(_ byte: UInt8) -> Bool {
    guard let baseAddress else { return false }
    return memchr(baseAddress, Int32(byte), count) != nil
  }

  fileprivate func skipping(_ count: Int) -> UnsafeRawBufferPointer {
    UnsafeRawBufferPointer(rebasing: self[count...])
  }
}
