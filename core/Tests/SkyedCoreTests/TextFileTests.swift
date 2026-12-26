import SkyedCore
import XCTest

/// Loads `data` and gives back what saving it unedited would write, or nil if it is read-only.
private func saved(_ data: Data) throws -> Data? {
  let file = try TextFile(data)
  guard case .editable(let encoding) = file.access else { return nil }
  return encoding.encode(file.text)
}

/// Compares every scalar. `==` on strings treats é and e + accent as the same text.
private func assertSameText(
  _ first: String, _ second: String, _ message: String = "", line: UInt = #line
) {
  XCTAssertTrue(first.utf8.elementsEqual(second.utf8), message, line: line)
}

final class SampleTests: XCTestCase {
  private static let folder = URL(filePath: #filePath)
    .deletingLastPathComponent().appending(path: "../../../testdata").standardizedFileURL

  private func load(_ name: String) throws -> TextFile {
    try TextFile(contentsOf: Self.folder.appending(path: name))
  }

  func testEveryTextSampleSavesBackIdentical() throws {
    let manifest = try String(
      contentsOf: Self.folder.appending(path: "SHA256SUMS"), encoding: .utf8)
    let names = manifest.split(separator: "\n").map { String($0.split(separator: " ")[1]) }
      .filter { $0 != "binary.bin" }
    XCTAssertGreaterThan(names.count, 30)
    let encodings: [String: TextEncoding] = [
      "utf8-bom.txt": .utf8WithBOM, "utf16-le.txt": .utf16LittleEndian,
      "utf16-be.txt": .utf16BigEndian,
    ]
    for name in names {
      try autoreleasepool {
        let encoding = encodings[name] ?? .utf8
        let file = try load(name)
        XCTAssertEqual(file.access, .editable(encoding), name)
        let original = try Data(contentsOf: Self.folder.appending(path: name))
        XCTAssertTrue(encoding.encode(file.text) == original, "\(name) changed")
      }
    }
  }

  func testBinarySampleIsRefused() {
    XCTAssertThrowsError(try load("binary.bin")) { XCTAssertTrue($0 is BinaryFileError) }
  }

  func testTextIsTheSameInEveryEncoding() throws {
    let text = try load("utf8.txt").text
    XCTAssertTrue(text.hasPrefix("Plain text\nAccents: é à"))
    for name in ["utf8-bom.txt", "utf16-le.txt", "utf16-be.txt"] {
      assertSameText(try load(name).text, text, name)
    }
  }
}

final class TextFileTests: XCTestCase {
  private func assertReadOnly(_ data: Data, shows text: String? = nil, line: UInt = #line) throws {
    let file = try TextFile(data)
    guard case .readOnly(let warning) = file.access else {
      return XCTFail("opened as \(file.access)", line: line)
    }
    XCTAssertTrue(warning.contains("read-only"), warning, line: line)
    if let text { assertSameText(file.text, text, file.text, line: line) }
  }

  private func assertBinary(_ data: Data, line: UInt = #line) {
    XCTAssertThrowsError(try TextFile(data), line: line) {
      XCTAssertTrue($0 is BinaryFileError, line: line)
    }
  }

  // MARK: Files that can be edited

  func testUnusualTextSurvivesInEveryEncoding() throws {
    let texts = [
      "", "\n", "no final newline", "final newline\n", "\r", "\r\n", "a\rb\nc\r\nd", "\n\r\n\r\r",
      "\u{85}\u{2028}\u{2029}\u{B}\u{C}", "\u{FEFF}", "a\u{FEFF}b", "e\u{301} é", "\u{1B}[31mred",
      "\u{FFFD}", "\u{FFFE}\u{FFFF}", "\u{10FFFF}", "😀", "\u{D7FF}\u{E000}", "\u{1}\u{1A}\u{7F}",
      "\u{4E00}",  // In UTF-16 it starts with a zero byte, so the file almost looks like UTF-32.
    ]
    for encoding in TextEncoding.allCases {
      for text in texts where !(encoding == .utf8 && text.hasPrefix("\u{FEFF}")) {
        let name = "\(encoding) \(text.debugDescription)"
        let data = encoding.encode(text)
        let file = try TextFile(data)
        XCTAssertEqual(file.access, .editable(encoding), name)
        assertSameText(file.text, text, name)
        XCTAssertEqual(encoding.encode(file.text), data, name)
      }
    }
  }

  func testEncodesExactBytes() {
    XCTAssertEqual(TextEncoding.utf8.encode("é"), Data([0xC3, 0xA9]))
    XCTAssertEqual(TextEncoding.utf8WithBOM.encode("é"), Data([0xEF, 0xBB, 0xBF, 0xC3, 0xA9]))
    XCTAssertEqual(
      TextEncoding.utf16LittleEndian.encode("é😀"),
      Data([0xFF, 0xFE, 0xE9, 0x00, 0x3D, 0xD8, 0x00, 0xDE]))
    XCTAssertEqual(
      TextEncoding.utf16BigEndian.encode("é😀"),
      Data([0xFE, 0xFF, 0x00, 0xE9, 0xD8, 0x3D, 0xDE, 0x00]))
  }

  func testByteOrderMarkIsNotPartOfTheText() throws {
    for encoding in TextEncoding.allCases {
      assertSameText(try TextFile(encoding.encode("a")).text, "a")
    }
  }

  func testLoadsDataThatDoesNotStartAtIndexZero() throws {
    for encoding in TextEncoding.allCases {
      let slice = (Data([0x41]) + encoding.encode("é😀")).dropFirst()
      assertSameText(try TextFile(slice).text, "é😀", "\(encoding)")
      XCTAssertEqual(try saved(slice), Data(slice))
    }
  }

  // MARK: Files that open read-only

  func testOtherEncodingsAreReadOnly() throws {
    let french = "Café crème, déjà vu €5\r\n"
    try assertReadOnly(french.data(using: .windowsCP1252)!, shows: french)
    let japanese = "これは日本語のテキストです。漢字とかな。\n"
    try assertReadOnly(japanese.data(using: .shiftJIS)!, shows: japanese)
    let russian = "Привет, это обычный текст на русском языке.\n"
    try assertReadOnly(russian.data(using: .windowsCP1251)!, shows: russian)
  }

  func testUTF32IsReadOnly() throws {
    let text = "Hello é 😀\n"
    try assertReadOnly(
      Data([0xFF, 0xFE, 0, 0]) + text.data(using: .utf32LittleEndian)!, shows: text)
    try assertReadOnly(Data([0, 0, 0xFE, 0xFF]) + text.data(using: .utf32BigEndian)!, shows: text)
  }

  func testUTF16WithoutByteOrderMarkIsReadOnly() throws {
    for text in [
      "Hello é\r\nš\n", "Hello Ā\n", "Привет, это обычный текст\n", "これは日本語です。\n漢字\n", "a😀",
    ] {
      try assertReadOnly(text.data(using: .utf16LittleEndian)!, shows: text)
      try assertReadOnly(text.data(using: .utf16BigEndian)!, shows: text)
    }
  }

  /// All its bytes are ASCII, so it would pass for UTF-8, and typing é would then damage it.
  func testISO2022IsReadOnly() throws {
    let text = "Hello これは日本語です。\n"
    try assertReadOnly(text.data(using: .iso2022JP)!, shows: text)
    for code in ["$@", "$B", "$)C"] { try assertReadOnly(Data("Hello \u{1B}\(code)".utf8)) }
  }

  func testOldTextWithAFewControlCharactersIsReadOnly() throws {
    let chat =
      "<Zoé> \u{2}bold\u{2} and \u{3}4red\u{3}\n"
      + String(repeating: "<Björn> Most lines have no colors\n", count: 3)
    try assertReadOnly(chat.data(using: .windowsCP1252)!, shows: chat)
    let dos = "Café crème, déjà vu\r\n\u{1A}"
    try assertReadOnly(dos.data(using: .windowsCP1252)!, shows: dos)
  }

  /// The encoding is guessed from a part of the file. That part must not end inside a character.
  func testLargeFilesInOtherEncodings() throws {
    let line = "これは日本語のテキストです。漢字とかな。"
    for start in ["", "a", "ab", String(repeating: "English first.\n", count: 10_000)] {
      let text = start + String(repeating: line + "\n", count: 5_000)
      try assertReadOnly(text.data(using: .shiftJIS)!, shows: text)
    }
    let mail = String(repeating: line + "\n", count: 5_000)
    try assertReadOnly(mail.data(using: .iso2022JP)!, shows: mail)
    for start in ["", "a", "ab", "abc"] {
      let noBreaks = start + String(repeating: line, count: 5_000)
      try assertReadOnly(noBreaks.data(using: .shiftJIS)!, shows: noBreaks)
      try assertReadOnly((noBreaks + "a").data(using: .japaneseEUC)!, shows: noBreaks + "a")
    }
    let oneLine = String(repeating: "Café crème ", count: 20_000)
    try assertReadOnly(oneLine.data(using: .windowsCP1252)!, shows: oneLine)
  }

  func testOneBadByteInALargeFileKeepsTheRestReadable() throws {
    let text = String(repeating: "Björn, Мила\n", count: 10_000)
    try assertReadOnly(Data(text.utf8) + [0xFF], shows: text + "\u{FFFD}")
  }

  func testTextThatFitsNoEncodingIsReadOnly() throws {
    let data = Data([0xF3, 0xB1, 0x86, 0xB9, 0x9E])
    try assertReadOnly(data, shows: String(decoding: data, as: UTF8.self))
  }

  func testDamagedFilesAreReadOnly() throws {
    try assertReadOnly(Data("abc é ".utf8) + [0xFF])
    try assertReadOnly(Data("cut off ".utf8) + [0xF0, 0x9F, 0x98])
    try assertReadOnly(Data([0xEF, 0xBB, 0xBF, 0x61, 0xFF]), shows: "a\u{FFFD}")
    // UTF-16 with half a character pair, then with half a unit.
    try assertReadOnly(Data([0xFF, 0xFE, 0x61, 0x00, 0x3D, 0xD8]), shows: "a\u{FFFD}")
    try assertReadOnly(Data([0xFE, 0xFF, 0x00, 0x61, 0xD8, 0x3D]), shows: "a\u{FFFD}")
    try assertReadOnly(Data([0xFF, 0xFE, 0x61, 0x00, 0x62]), shows: "a\u{FFFD}")
  }

  func testOverlongUTF8AndEncodedSurrogatesAreNotEditable() throws {
    XCTAssertNil(try saved(Data([0x61, 0xC1, 0xA1])))
    XCTAssertNil(try saved(Data([0x61, 0xED, 0xA0, 0x80])))
  }

  // MARK: Files that don't open

  func testBinaryFilesAreRefused() {
    assertBinary(Data("text with a \0 in it".utf8))
    assertBinary(Data("text with a \0 in it!".utf8))
    assertBinary(Data(String(repeating: "x", count: 100_000).utf8) + [0])
    assertBinary(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D]))
    assertBinary(Data([0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0, 0, 0x01, 0, 0, 0, 0]))
    // No zero byte, but control characters that no text encoding uses.
    assertBinary(Data([0x1F, 0x8B, 0x08, 0x02, 0xFF, 0x03]))
    assertBinary(Data([0x0E, 0x19, 0x1C, 0x1F, 0xFF, 0x41, 0x42, 0x43]))
    // Marked as text, with a zero character inside.
    for encoding in TextEncoding.allCases { assertBinary(encoding.encode("a\0b")) }
    assertBinary(Data([0xFF, 0xFE, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF]))
    assertBinary(Data([0xFF, 0xFE, 0, 0, 0x61, 0, 0, 0, 0, 0, 0, 0]))
    // Zeros on one side only, as in UTF-16 without a mark, but not valid UTF-16 text.
    assertBinary(Data([0x61, 0, 0x01, 0]))
    assertBinary(Data([0x61, 0, 0x3D, 0xD8]))
    assertBinary(Data([0x61, 0, 0x62]))
    // Valid UTF-16, but with a character that doesn't exist.
    assertBinary(Data([0x61, 0, 0x78, 0x03]))
  }

  // MARK: The edges between text and binary

  func testWhichControlCharactersAreRareInText() throws {
    let common: [UInt8] = [0x07, 0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x1B]
    let letters = Data(repeating: 0x61, count: 17)
    for byte in UInt8(0)..<0x20 {
      // É in Windows-1252, so this isn't UTF-8.
      let data = letters + [0xC9, byte]
      if common.contains(byte) { try assertReadOnly(data) } else { assertBinary(data) }
    }
    try assertReadOnly(letters + [0xC9, 0x20])
    // One in 20 is the most that text can have.
    try assertReadOnly(letters + [0x61, 0xC9, 0x01])
  }

  func testEdgesOfUTF16WithoutByteOrderMark() throws {
    // There has to be a character in ASCII's range.
    try assertReadOnly(Data([0x7F, 0]), shows: "\u{7F}")
    assertBinary(Data([0x80, 0]))
    // Both byte orders have one.
    try assertReadOnly(Data([0x61, 0, 0, 0x62]), shows: "a\u{6200}")
    // If all bytes could be ASCII, half of the characters have to be.
    try assertReadOnly(Data([0x61, 0, 0x62, 0x63]), shows: "a\u{6362}")
    assertBinary(Data([0x61, 0, 0x62, 0x63, 0x64, 0x65]))
    assertBinary(Data([0x61, 0, 0x62, 0x7F, 0x63, 0x7F]))
    try assertReadOnly(Data([0x61, 0, 0x62, 0x80, 0x63, 0x80]), shows: "a\u{8062}\u{8063}")
    // Not all of a large file is searched for characters that don't exist.
    for (count, isBinary) in [((1 << 16) - 1, true), (1 << 16, false)] {
      let text = String(repeating: "a", count: count) + "\u{378}" + String(repeating: "a", count: 9)
      let data = text.data(using: .utf16LittleEndian)!
      if isBinary { assertBinary(data) } else { try assertReadOnly(data, shows: text) }
    }
  }

  func testAFileThatOnlyStartsLikeUTF32() {
    assertBinary(Data([0, 0, 0xFE, 0, 0, 0, 0, 0x61]))
  }

  func testBinaryErrorExplainsItself() {
    XCTAssertEqual(
      BinaryFileError().localizedDescription, "This is a binary file. Skyed only opens text.")
  }

  func testMissingFileAndFolderThrow() {
    let folder = FileManager.default.temporaryDirectory
    XCTAssertThrowsError(try TextFile(contentsOf: folder))
    XCTAssertThrowsError(try TextFile(contentsOf: folder.appending(path: UUID().uuidString)))
  }

  // MARK: Random input

  func testRandomTextSurvives() throws {
    let pieces = [
      "\n", "\r", "\r\n", "a", "é", "e\u{301}", "\u{FEFF}", "日", "😀", "👨‍👩‍👧", "\t", "\u{2028}",
    ]
    for seed in 0..<2_000 {
      var random = Random(state: UInt64(seed))
      let encoding = TextEncoding.allCases.randomElement(using: &random)!
      // The first letter keeps a random U+FEFF from being read as a byte order mark.
      let text =
        "x"
        + (0..<Int.random(in: 0..<50, using: &random))
        .map { _ in pieces.randomElement(using: &random)! }.joined()
      let file = try TextFile(encoding.encode(text))
      XCTAssertEqual(file.access, .editable(encoding), "seed \(seed)")
      assertSameText(file.text, text, "seed \(seed)")
    }
  }

  func testRandomBytesNeverChange() throws {
    let starts: [[UInt8]] = [[], [0xEF, 0xBB, 0xBF], [0xFF, 0xFE], [0xFE, 0xFF]]
    var editable = 0
    for seed in 0..<20_000 {
      var random = Random(state: UInt64(seed))
      let lowest: UInt8 = Bool.random(using: &random) ? 0 : 0x20
      let data = Data(
        starts.randomElement(using: &random)!
          + (0..<Int.random(in: 0..<12, using: &random)).map { _ in
            UInt8.random(in: lowest...0xFF, using: &random)
          })
      do {
        guard let copy = try saved(data) else { continue }
        XCTAssertEqual(copy, data, "seed \(seed)")
        editable += 1
      } catch { XCTAssertTrue(error is BinaryFileError, "seed \(seed)") }
    }
    XCTAssertGreaterThan(editable, 1_000)
  }
}
