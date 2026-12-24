import Foundation

/// The encodings Skyed can save, so the only ones it lets anyone edit.
public enum TextEncoding: CaseIterable, Sendable {
  case utf8, utf8WithBOM, utf16LittleEndian, utf16BigEndian

  /// The bytes at the start of a file that name its encoding.
  var byteOrderMark: [UInt8] {
    switch self {
    case .utf8: []
    case .utf8WithBOM: [0xEF, 0xBB, 0xBF]
    case .utf16LittleEndian: [0xFF, 0xFE]
    case .utf16BigEndian: [0xFE, 0xFF]
    }
  }

  /// The bytes to save. Text that wasn't edited gives back exactly the bytes it was loaded from.
  public func encode(_ text: String) -> Data {
    var data = Data(byteOrderMark)
    switch self {
    case .utf8, .utf8WithBOM:
      data.append(contentsOf: text.utf8)
    case .utf16LittleEndian:
      text.utf16.map(\.littleEndian).withUnsafeBytes { data.append(contentsOf: $0) }
    case .utf16BigEndian:
      text.utf16.map(\.bigEndian).withUnsafeBytes { data.append(contentsOf: $0) }
    }
    return data
  }
}
