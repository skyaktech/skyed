import Foundation
import Testing

@testable import FileRequest

@Suite final class FileRequestTests {
  private let folder = FileManager.default.temporaryDirectory
    .appending(path: "file-request-\(UUID().uuidString)")

  init() throws {
    try FileManager.default.createDirectory(
      at: folder.appending(path: "src"), withIntermediateDirectories: true)
    for name in ["main.rs", "odd:7", "src/lib.rs"] {
      try Data("text".utf8).write(to: folder.appending(path: name))
    }
  }

  deinit { try? FileManager.default.removeItem(at: folder) }

  private func parse(_ argument: String) throws -> (String, Int?) {
    let request = try FileRequest(argument: argument, in: folder.path)
    let path = request.file.path(percentEncoded: false)
    try #require(path.hasPrefix(folder.path + "/"))
    return (String(path.dropFirst(folder.path.count + 1)), request.line)
  }

  @Test(
    arguments: [
      ("main.rs", "main.rs", nil),
      ("main.rs:42", "main.rs", 42),
      ("src/lib.rs:3", "src/lib.rs", 3),
      // Compilers add the column.
      ("main.rs:42:7", "main.rs", 42),
      ("main.rs:99999999999999999999", "main.rs", Int.max),
      // A file with exactly this name goes first.
      ("odd:7", "odd:7", nil),
      ("odd:7:12", "odd:7", 12),
      // Names that don't exist yet.
      ("new.txt", "new.txt", nil),
      ("src/new.txt", "src/new.txt", nil),
      ("new.txt:5", "new.txt", 5),
      ("12:30 é #1?.txt", "12:30 é #1?.txt", nil),
      ("main.rs:", "main.rs:", nil),
      (":5", ":5", nil),
    ] as [(String, String, Int?)])
  func readsArguments(_ argument: String, _ path: String, _ line: Int?) throws {
    let result = try parse(argument)
    #expect(result.0 == path)
    #expect(result.1 == line)
  }

  @Test func takesFullPaths() throws {
    let path = folder.appending(path: "main.rs").path
    let request = try FileRequest(argument: path + ":2", in: "/")
    #expect(request.file.path == path)
    #expect(request.line == 2)
  }

  /// `..` after a link means the folder above the one it links to.
  @Test func leavesLinksToMacOS() throws {
    try FileManager.default.createSymbolicLink(
      at: folder.appending(path: "link"), withDestinationURL: folder.appending(path: "src"))
    let request = try FileRequest(argument: "link/../main.rs", in: folder.path)
    #expect(try Data(contentsOf: request.file) == Data("text".utf8))
    #expect(request.file.path.hasSuffix("link/../main.rs"))
  }

  @Test(arguments: ["src", "src/", ".", "", "src:4"])
  func refusesFolders(_ argument: String) {
    #expect(throws: ArgumentError.isFolder) {
      try FileRequest(argument: argument, in: self.folder.path)
    }
  }

  @Test(arguments: ["missing/new.txt", "missing/new.txt:4", "missing/", "main.rs/new.txt"])
  func refusesNewFilesWithoutAFolder(_ argument: String) {
    #expect(throws: ArgumentError.missingFolder) {
      try FileRequest(argument: argument, in: self.folder.path)
    }
  }

  /// macOS gives no path for the current folder if it was deleted. The name must not end up in `/`.
  @Test func needsAFolderForRelativeNames() throws {
    #expect(throws: ArgumentError.unknownFolder) {
      try FileRequest(argument: "etc/hosts", in: "")
    }
    #expect(try FileRequest(argument: "/etc/hosts", in: "").file.path == "/etc/hosts")
  }

  @Test(arguments: ["/a/b.txt", "/a b/é #1?%20&line=3.txt", "/a/12:30", "//a/link/../b", "/日本"])
  func survivesTheTripToTheApp(_ path: String) throws {
    for line in [nil, 42] {
      let request = FileRequest(file: URL(filePath: path), line: line)
      let received = try #require(FileRequest(url: URL(string: request.url.absoluteString)!))
      #expect(received.file.path(percentEncoded: false) == request.file.path(percentEncoded: false))
      #expect(received.line == line)
    }
  }

  @Test func ignoresOtherURLs() {
    #expect(FileRequest(url: URL(filePath: "/a.txt")) == nil)
    #expect(FileRequest(url: URL(string: "https://example.com/a.txt")!) == nil)
    #expect(FileRequest(url: URL(string: "skyed:?line=3")!) == nil)
  }
}
