import AppKit
import FileRequest

let usage = """
  usage: skyed [file[:line] ...]

  Opens files in Skyed. A file that doesn't exist yet is created when you save it.

  """

@Sendable func complain(_ text: String) { FileHandle.standardError.write(Data(text.utf8)) }

/// The app that this command is inside of, at Skyed.app/Contents/Helpers/skyed. The path that macOS
/// gives has no links in it, so a link to the command works too.
func findApp() -> URL? {
  var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
  let length = Int(proc_pidpath(getpid(), &path, UInt32(path.count)))
  guard length > 0 else { return nil }
  let app = URL(filePath: String(decoding: path.prefix(length), as: UTF8.self))
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  return app.pathExtension == "app" ? app : nil
}

let arguments = CommandLine.arguments.dropFirst()
if arguments.contains("--help") || arguments.contains("-h") {
  print(usage, terminator: "")
  exit(0)
}
if let option = arguments.first(where: { $0.hasPrefix("-") }) {
  complain("skyed: there is no option \(option)\n\(usage)")
  exit(2)
}

var status: Int32 = 0
var urls: [URL] = []
for argument in arguments {
  do {
    let folder = FileManager.default.currentDirectoryPath
    urls.append(try FileRequest(argument: argument, in: folder).url)
  } catch {
    complain("skyed: \(argument): \(error.localizedDescription)\n")
    status = 1
  }
}
if urls.isEmpty, !arguments.isEmpty { exit(status) }

guard let app = findApp() else {
  complain(
    "skyed: This command only works inside Skyed.app. Make a link to it instead of a copy.\n")
  exit(1)
}
// macOS starts Skyed only if it isn't running yet.
let configuration = NSWorkspace.OpenConfiguration()
let finish: @Sendable (NSRunningApplication?, Error?) -> Void = { [status] _, error in
  if let error { complain("skyed: \(error.localizedDescription)\n") }
  exit(error == nil ? status : 1)
}
if urls.isEmpty {
  NSWorkspace.shared.openApplication(
    at: app, configuration: configuration, completionHandler: finish)
} else {
  NSWorkspace.shared.open(
    urls, withApplicationAt: app, configuration: configuration, completionHandler: finish)
}
dispatchMain()
