import AppKit

/// Loads UTF-8 in pieces of 1 MB. Setting the whole text at once left a second copy of a 100 MB
/// file in memory. A byte order mark stays in the text, so it is saved again.
/// Returns the size in bytes.
@MainActor func loadText(from url: URL, into textView: NSTextView) throws -> Int {
  let data = try Data(contentsOf: url, options: .mappedIfSafe)
  let storage = textView.textStorage!
  let attributes = textView.typingAttributes
  storage.beginEditing()
  defer { storage.endEditing() }
  try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
    var start = 0
    while start < bytes.count {
      var end = min(start + 1 << 20, bytes.count)
      while end < bytes.count, bytes[end] & 0xC0 == 0x80 { end -= 1 }  // Not inside a character.
      try autoreleasepool {
        guard end > start, let piece = String(validating: bytes[start..<end], as: UTF8.self) else {
          throw CocoaError(.fileReadInapplicableStringEncoding, userInfo: [NSURLErrorKey: url])
        }
        let units = Array(piece.utf16)
        CFStringAppendCharacters(storage.mutableString, units, units.count)
      }
      start = end
    }
  }
  storage.setAttributes(attributes, range: NSRange(location: 0, length: storage.length))
  return data.count
}

/// Writes a new file, then swaps it in.
func write(_ text: String, to url: URL) throws {
  let files = FileManager.default
  let folder = try files.url(
    for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
  defer { try? files.removeItem(at: folder) }
  let new = folder.appending(path: url.lastPathComponent)
  try Data(text.utf8).write(to: new)
  _ = try files.replaceItemAt(url, withItemAt: new)
}
