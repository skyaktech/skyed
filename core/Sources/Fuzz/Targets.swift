import Foundation
import SkyedCore

struct Target: Sendable {
  /// Stops the program if something is wrong with what the code does with these bytes.
  let run: @Sendable ([UInt8]) -> Void
  /// What to start from, and what to put in often.
  let seeds, pieces: [[UInt8]]
  /// Seconds until an input counts as a hang, after its task was cancelled.
  var patience = 20.0
}

let targets: [String: Target] = [
  "load": Target(run: load, seeds: samples, pieces: textPieces),
  "save": Target(run: save, seeds: samples.map { [0, 0] + $0 }, pieces: textPieces),
  "find": Target(run: find, seeds: searches, pieces: textPieces + patternPieces),
  // For tests/fuzz_test.py: these show that the fuzzer notices what it should.
  "planted-crash": Target(
    run: { bytes in
      if bytes.count > 3, bytes[0] == 0x42 {
        if bytes[1] == 0x55 {
          if bytes[2] == 0x47 { if bytes[3] == 0x21 { fatalError("planted") } }
        }
      }
    }, seeds: [], pieces: [[0x20]]),
  "planted-hang": Target(
    run: { bytes in while bytes.first == 0x5A { usleep(1000) } },
    seeds: [], pieces: [[0x20]], patience: 1),
]

/// Like `precondition`, but optimized builds keep the message.
private func require(_ condition: Bool, _ message: @autoclosure () -> String) {
  if !condition { fatalError(message()) }
}

/// Small files in every encoding.
private let samples: [[UInt8]] = {
  let text = "Plain é\r\nこれは日本語 😀\n\tПривет\r"
  let encoded = TextEncoding.allCases.map { [UInt8]($0.encode(text)) }
  let others: [String.Encoding] = [
    .utf16LittleEndian, .utf16BigEndian, .utf32, .shiftJIS, .iso2022JP, .windowsCP1252,
  ]
  return encoded + others.compactMap { "Café, これ\n".data(using: $0).map { [UInt8]($0) } }
    + [[UInt8]("Café crème\n".data(using: .windowsCP1252)!)]
}()

private let textPieces: [[UInt8]] =
  [
    "\n", "\r\n", "\r", "\t", "a", "é", "e\u{301}", "日", "😀", "👨‍👩‍👧", "\u{FEFF}", "\u{2028}",
    "\u{1B}$B", "\u{1B}(B", "\0",
  ].map { [UInt8]($0.utf8) } + [
    [0xEF, 0xBB, 0xBF], [0xFF, 0xFE], [0xFE, 0xFF], [0xFF, 0xFE, 0, 0], [0, 0, 0xFE, 0xFF],
    [0x3D, 0xD8], [0xD8, 0x3D], [0x00, 0xDE], [0xDE, 0x00], [0xE9], [0x82, 0xA0],
  ]

private let patternPieces: [[UInt8]] = [
  "(", ")", "(?:", "(?=", "(?<=", "(?<!", "(?<n>", "\\k<n>", "(?>", "(?i)", "(?m)", "(?x)", "[",
  "]", "[^", "&&", "--", "\\p{L}", "\\b", "\\B", "\\G", "\\X", "\\R", "\\1", "\\Q", "\\E",
  "\\x{1F600}", "\\N{SPACE}", "|", "*", "+", "?", "*+", "+?", "{2}", "{1,}", "{0,9}", ".", "^", "$",
  "\\A", "\\z", "$1", "$0", "\\n", "\\",
].map { [UInt8]($0.utf8) }

private let searches: [[UInt8]] = [
  "\0é\0x\0Café cafe\u{301}", "\u{1}(\\w+) \0$1\\n\0one two three", "\u{1}^a*$\0-\0aaa\r\nb\n\naa",
  "\u{3}(a+)+b\0\0aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "\0👨\0\0👨‍👩‍👧 👨", "\u{4}a\0b\0a\u{3D}\u{58}a",
].map { [UInt8]($0.utf8) }

/// Loading never changes a file that can be edited.
private func load(_ bytes: [UInt8]) {
  let data = Data(bytes)
  do {
    let file = try TextFile(data)
    if case .editable(let encoding) = file.access {
      require(encoding.encode(file.text) == data, "saving would change the file")
    }
  } catch { require(error is BinaryFileError, "\(error)") }
}

/// A folder for the files of the save target.
let folder: URL = {
  let folder = FileManager.default.temporaryDirectory.appending(path: "fuzz-\(getpid())")
  try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  return folder
}()

/// Saves over whatever the first byte says is there. The file ends up with all of the new text, or
/// it still has all of the old one.
private func save(_ bytes: [UInt8]) {
  guard bytes.count > 1 else { return }
  let files = FileManager.default
  let text = String(decoding: bytes[2...], as: UTF8.self)
  let encoding = TextEncoding.allCases[Int(bytes[1]) % TextEncoding.allCases.count]
  let old = Data(bytes.reversed())
  let file = folder.appending(path: "file")
  let link = folder.appending(path: "link")
  var url = file
  func names() -> [String] { try! files.contentsOfDirectory(atPath: folder.path).sorted() }
  defer {
    chmod(folder.path, 0o755)
    for name in names() { unlink(folder.appending(path: name).path) }
  }

  let exists = bytes[0] & 1 == 0
  if exists { try! old.write(to: file) }
  if bytes[0] & 2 != 0 {
    try! files.createSymbolicLink(atPath: link.path, withDestinationPath: "file")
    url = link
  }
  let version = try! FileVersion(of: url)
  var expected: SaveError?
  var kept = exists ? old : nil
  switch bytes[0] >> 2 & 7 {
  case 1 where exists:
    chmod(file.path, 0o444)
    expected = .readOnly
  case 2:
    chmod(folder.path, 0o555)
    expected = .readOnly
  case 3:
    url.append(path: "file")
    expected = .missingFolder
  case 4:
    kept = Data("theirs".utf8)
    try! kept!.write(to: file, options: .atomic)
    expected = .changedOnDisk
  case 5 where exists:
    unlink(file.path)
    kept = nil
    expected = .changedOnDisk
  default: break
  }

  let before = names()
  do {
    let saved = try TextFile.save(text, as: encoding, to: url, replacing: version)
    require(expected == nil, "saved, but expected \(expected!)")
    require(try! Data(contentsOf: file) == encoding.encode(text), "saved something else")
    require(try! FileVersion(of: file) == saved, "the version is of another file")
    require(names() == Set(before + ["file"]).sorted(), "left something behind")
    let loaded = try? TextFile(contentsOf: url)
    if case .editable(encoding) = loaded?.access {
      require(loaded!.text.utf8.elementsEqual(text.utf8), "loads as something else")
    }
  } catch {
    require(error == expected, "\(error), but expected \(String(describing: expected))")
    require((try? Data(contentsOf: file)) == kept, "a failed save changed the file")
    require(names() == before, "a failed save left something behind")
  }
}

/// The first byte has the options. Then come the query, the replacement and the text, with zeros
/// between them.
private func find(_ bytes: [UInt8]) {
  let parts = bytes.dropFirst().split(separator: 0, maxSplits: 2, omittingEmptySubsequences: false)
  guard let options = bytes.first, parts.count == 3 else { return }
  let query = String(decoding: parts[0], as: UTF8.self)
  let replacement = String(decoding: parts[1], as: UTF8.self)
  var text = String(decoding: parts[2], as: UTF8.self)
  if options & 4 != 0 {  // Any units, even half an emoji.
    let units = [UInt8](parts[2]).withUnsafeBytes { bytes in
      (0..<bytes.count / 2).map { bytes.loadUnaligned(fromByteOffset: $0 * 2, as: UInt16.self) }
    }
    text = NSString(characters: units, length: units.count) as String
  }
  let units = text as NSString
  do {
    // The find bar waits for this part. In processor time, so other work on the Mac doesn't count. An
    // honest 130 KB takes 2 seconds here, and 0.5 without the memory checks.
    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    let search = try Search(query, isRegex: options & 1 != 0, matchesCase: options & 2 != 0)
    let time = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
    require(time < 10_000_000_000, "freezes the find bar")
    let matches = try search.matches(in: text)
    var end = 0
    for match in matches {
      require(match.lowerBound >= end && match.upperBound <= units.length, "bad range")
      end = match.upperBound
    }
    let all = try search.replaceAll(in: text, with: replacement)
    require(all?.count ?? 0 == matches.count, "replaced \(all?.count ?? 0) of \(matches.count)")
    guard let all, let first = matches.first else { return }
    require(all.range == first.lowerBound..<end, "replaced another range")
    guard matches.count <= 20 else { return }
    let one = NSMutableString()
    for (index, match) in matches.enumerated() {
      let new = try search.replacement(for: match, in: text, with: replacement)
      require(new != nil, "no replacement for a match")
      one.append(new!)
      if index + 1 < matches.count {
        let between = match.upperBound..<matches[index + 1].lowerBound
        one.append(units.substring(with: NSRange(between)))
      }
    }
    require(one.isEqual(to: all.text), "one by one gives another text")
  } catch { require(error is SearchError || error is CancellationError, "\(error)") }
}
