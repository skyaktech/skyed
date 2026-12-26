import Foundation

public enum SaveError: LocalizedError, Equatable {
  /// Another app changed, deleted or created the file. To overwrite it anyway, get its
  /// `FileVersion` again and save with that.
  case changedOnDisk
  case readOnly, missingFolder, diskFull
  /// Anything else, as an `errno` code.
  case other(Int32)

  init(_ code: Int32) {
    switch code {
    case EACCES, EPERM, EROFS: self = .readOnly
    case ENOENT, ENOTDIR: self = .missingFolder
    case ENOSPC, EDQUOT: self = .diskFull
    default: self = .other(code)
    }
  }

  public var errorDescription: String? {
    switch self {
    case .changedOnDisk: "Another app changed this file."
    case .readOnly: "You don't have permission to change this file or its folder."
    case .missingFolder: "The folder of this file doesn't exist."
    case .diskFull: "The disk is full."
    case .other(let code): "The file couldn't be saved: \(String(cString: strerror(code)))."
    }
  }
}

/// Tells whether a file is still the one that was loaded or saved. New attributes or permissions
/// don't count as a change.
public struct FileVersion: Equatable, Sendable {
  /// Empty if there is no file.
  private let identity: [Int]

  /// There is no file yet.
  public static let missing = FileVersion(identity: [])

  private init(identity: [Int]) { self.identity = identity }

  init(_ info: stat) {
    let time = info.st_mtimespec
    identity = [
      Int(info.st_dev), Int(bitPattern: UInt(info.st_ino)), Int(info.st_size), time.tv_sec,
      time.tv_nsec,
    ]
  }

  public init(of url: URL) throws(SaveError) {
    var info = stat()
    if stat(url.path(percentEncoded: false), &info) == 0 {
      self.init(info)
    } else if errno == ENOENT {
      self = .missing
    } else {
      throw SaveError(errno)
    }
  }
}

extension TextFile {
  /// Writes a new file next to the old one, then swaps it in. Whatever goes wrong, even if Skyed is
  /// killed, the file has either all of its old text or all of the new.
  ///
  /// Throws if the file is no longer `version`. Returns the version to pass to the next save.
  /// If the file has hard links, the others keep the old text.
  @discardableResult
  public static func save(
    _ text: String, as encoding: TextEncoding, to url: URL, replacing version: FileVersion
  ) throws(SaveError) -> FileVersion {
    try save(text, as: encoding, to: url, replacing: version, beforeSwap: {})
  }

  /// The file that saving to `url` writes, after following links. It may not exist yet. Two URLs with
  /// the same result are the same file.
  public static func path(of url: URL) throws(SaveError) -> String {
    try resolve(url.path(percentEncoded: false))
  }

  /// `beforeSwap` lets the tests change the file at the worst moment.
  static func save(
    _ text: String, as encoding: TextEncoding, to url: URL, replacing version: FileVersion,
    beforeSwap: () -> Void
  ) throws(SaveError) -> FileVersion {
    let path = try path(of: url)
    // Swapping would work on a read-only file too, so this asks for permission to write.
    let old = open(path, O_RDWR | O_CLOEXEC)
    let exists = old != -1
    defer { if exists { close(old) } }
    if exists {
      try check(Darwin.access(path, Int32(_DELETE_OK)))
    } else if errno != ENOENT {
      throw SaveError(errno)
    }

    // Nobody else can read it until it has the permissions of the old file.
    let newPath = (path as NSString).deletingLastPathComponent + "/.skyed-\(UUID().uuidString)"
    let new = open(newPath, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC, exists ? 0o600 : 0o666)
    try check(new)
    defer {
      close(new)
      unlink(newPath)  // Does nothing after the swap.
    }
    // The access list from the folder could let others read the file, or stop the swap. An old file
    // keeps its own list, and a new one gets the folder's after the swap.
    let accessList = acl_get_fd(exists ? old : new)
    let noAccessList = acl_init(0)
    defer { for list in [accessList, noAccessList] { acl_free(UnsafeMutableRawPointer(list)) } }
    acl_set_fd(new, noAccessList)  // Fails if the disk has no access lists.
    try write(encoding.encode(text), to: new)
    if exists {
      try copyMetadata(from: old, to: new, at: newPath)
      if let accessList { try check(acl_set_fd(new, accessList)) }
    }
    // The text must reach the disk before the swap does, in case the power fails. Not every disk
    // has barriers.
    if fcntl(new, F_BARRIERFSYNC) == -1 { try check(fsync(new)) }

    beforeSwap()
    var info = stat()
    try check(fstat(new, &info))
    guard try FileVersion(of: URL(filePath: path)) == version else { throw .changedOnDisk }
    try check(rename(newPath, path))
    if !exists, let accessList { acl_set_fd(new, accessList) }
    return FileVersion(info)
  }
}

/// Follows symlinks, so that saving replaces the file and not the link. Also gives the name as it
/// is on disk, where upper and lower case can differ from `path`.
private func resolve(_ path: String) throws(SaveError) -> String {
  if let real = realpath(path, nil) {
    defer { free(real) }
    return String(cString: real)
  }
  guard errno == ENOENT else { throw SaveError(errno) }
  let folder = (path as NSString).deletingLastPathComponent
  // Either there is no file yet, or this links to a file that doesn't exist yet.
  guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path) else {
    guard let real = realpath(folder, nil) else { throw SaveError(errno) }
    defer { free(real) }
    let name = (path as NSString).lastPathComponent
    return (String(cString: real) as NSString).appendingPathComponent(name)
  }
  return try resolve(target.hasPrefix("/") ? target : "\(folder)/\(target)")
}

/// macOS can't write 2 GB or more at once, and any write can stop early.
func write(_ data: Data, to file: Int32, inPartsOf size: Int = 1 << 30) throws(SaveError) {
  var written = 0
  while written < data.count {
    let count = data.withUnsafeBytes {
      Darwin.write(file, $0.baseAddress! + written, min($0.count - written, size))
    }
    try check(Int32(clamping: count))
    written += count
  }
}

/// Copies permissions, extended attributes and the creation date, but not the access list.
private func copyMetadata(from old: Int32, to new: Int32, at path: String) throws(SaveError) {
  try check(fcopyfile(old, new, nil, copyfile_flags_t(COPYFILE_STAT | COPYFILE_XATTR)))
  var oldInfo = stat()
  var newInfo = stat()
  try check(fstat(old, &oldInfo))
  try check(fstat(new, &newInfo))

  // Users can't give a file to a group they aren't in. Then the group it has now gets no access.
  // As with any edit, set-user-ID and the like are dropped.
  let sameGroup = oldInfo.st_gid == newInfo.st_gid
  try check(fchmod(new, oldInfo.st_mode & (sameGroup ? 0o777 : 0o707)))

  // macOS rewrote where a download came from while copying it.
  let quarantine = "com.apple.quarantine"
  var value = [UInt8](repeating: 0, count: 4096)
  let size = fgetxattr(old, quarantine, &value, value.count, 0, 0)
  if size > 0 { try check(fsetxattr(new, quarantine, value, size, 0, 0)) }

  // The modification date was copied too, and the creation date wasn't. Not every disk has those.
  let created = oldInfo.st_birthtimespec
  let date = Date(
    timeIntervalSince1970: Double(created.tv_sec) + Double(created.tv_nsec) / 1_000_000_000)
  try? FileManager.default.setAttributes([.creationDate: date], ofItemAtPath: path)
  try check(futimens(new, nil))
}

private func check(_ result: Int32) throws(SaveError) {
  if result == -1 { throw SaveError(errno) }
}
