import Foundation

/// A file that `skyed` asks the app to open. It travels as a URL such as `skyed:///a.txt?line=4`,
/// sent to this one app. The app doesn't register `skyed:`, so web pages can't use it.
public struct FileRequest: Equatable, Sendable {
  /// It may not exist yet.
  public var file: URL
  /// Counts from 1, but may not exist either.
  public var line: Int?

  public init(file: URL, line: Int? = nil) {
    self.file = file
    self.line = line
  }

  /// Reads `file`, `file:line` or `file:line:column`, as compilers write it. The column is ignored.
  public init(argument: String, in folder: String) throws(ArgumentError) {
    // macOS gives no path for a current folder that was deleted or can't be read.
    if folder.isEmpty, !argument.hasPrefix("/") { throw .unknownFolder }
    // Links and `..` stay in it, because macOS knows best what they mean.
    let full = argument.hasPrefix("/") ? argument : "\(folder)/\(argument)"
    var (path, line) = (full, Int?.none)
    // A file with exactly this name goes first. Otherwise this takes off the column, then the line.
    for _ in 1...2 where !FileManager.default.fileExists(atPath: path) {
      guard let match = path.wholeMatch(of: /(.*[^\/]):([0-9]+)/) else { break }
      (path, line) = (String(match.1), Int(match.2) ?? .max)
    }

    var isFolder: ObjCBool = false
    if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) {
      if isFolder.boolValue { throw .isFolder }
    } else {
      let parent = path[..<path.lastIndex(of: "/")!] + "/"
      guard !path.hasSuffix("/"), FileManager.default.fileExists(atPath: String(parent)) else {
        throw .missingFolder
      }
    }
    self.init(file: URL(filePath: path, directoryHint: .notDirectory), line: line)
  }

  public var url: URL {
    var parts = URLComponents()
    parts.scheme = "skyed"
    parts.host = ""
    parts.path = file.path(percentEncoded: false)
    parts.queryItems = line.map { [URLQueryItem(name: "line", value: "\($0)")] }
    return parts.url!
  }

  /// Nil if `url` doesn't come from `skyed`.
  public init?(url: URL) {
    guard url.scheme == "skyed",
      let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
      parts.path.hasPrefix("/")
    else { return nil }
    let line = parts.queryItems?.first { $0.name == "line" }?.value
    self.init(
      file: URL(filePath: parts.path, directoryHint: .notDirectory), line: line.flatMap { Int($0) })
  }
}

public enum ArgumentError: LocalizedError {
  case isFolder, missingFolder, unknownFolder

  public var errorDescription: String? {
    switch self {
    case .isFolder: "This is a folder. Skyed only opens files."
    case .missingFolder: "The folder doesn't exist."
    case .unknownFolder: "The current folder can't be read. Use a full path."
    }
  }
}
