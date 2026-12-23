import AppKit

// The tests set these keys in the fixture's Info.plist.
func setting(_ key: String) -> Double {
  (Bundle.main.object(forInfoDictionaryKey: key) as? NSNumber)?.doubleValue ?? 0
}

if CommandLine.arguments.dropFirst().first == "helper" {
  // Random bytes, so macOS can't compress the memory away. Exits by itself if a test fails.
  var bytes = [UInt8](repeating: 0, count: Int(CommandLine.arguments[2])! << 20)
  arc4random_buf(&bytes, bytes.count)
  sleep(60)
  exit(Int32(bytes[0]) & 0)
}
if CommandLine.arguments.dropFirst().first == "burn" {
  let end = Date.now + 1.5
  while Date.now < end {}
  exit(0)
}

final class Fixture: NSObject, NSApplicationDelegate {
  var window: NSWindow?
  var openedFile = false
  var launched = false

  func application(_: NSApplication, open urls: [URL]) {
    if launched { reportText(after: setting("AnotherDelay")) }
    openedFile = urls.map(\.lastPathComponent) == ["sample.txt"]
  }

  func applicationDidFinishLaunching(_: Notification) {
    launched = true
    let helperMB = Int(setting("HelperMB"))
    if helperMB > 0 {
      // `&` makes launchd the helper's parent, as it is for XPC services.
      let shell = Process()
      shell.executableURL = URL(filePath: "/bin/sh")
      shell.arguments = ["-c", "\"$0\" helper \(helperMB) &", Bundle.main.executablePath!]
      try! shell.run()
    }
    if setting("HelperBurns") > 0 {
      try! Process.run(Bundle.main.executableURL!, arguments: ["burn"])
    }
    if setting("Busy") > 0 {
      Thread.detachNewThread { while true {} }
    }
    if setting("NoWindow") > 0 { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + setting("WindowDelay")) {
      if setting("NeedsFile") > 0 && !self.openedFile { return }
      let window = NSWindow(
        contentRect: NSRect(x: 100, y: 100, width: 300, height: 200),
        styleMask: [.titled], backing: .buffered, defer: false)
      window.orderFrontRegardless()
      self.window = window
    }
    reportText(after: setting("TextDelay"))
    if let path = ProcessInfo.processInfo.environment["SKYED_BENCH_KEYS"] {
      let lines = (1...Int(setting("Keys"))).map { "1000 \(1000 + $0 * 1_000_000)\n" }
      try! lines.joined().write(toFile: path, atomically: true, encoding: .utf8)
    }
  }

  func reportText(after delay: Double) {
    guard let path = ProcessInfo.processInfo.environment["SKYED_BENCH_FIRST_TEXT"], delay > 0
    else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
      let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
      try! "\(now)\n".write(toFile: path, atomically: true, encoding: .utf8)
    }
  }

  func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
    setting("IgnoresQuit") > 0 ? .terminateCancel : .terminateNow
  }
}

let fixture = Fixture()
NSApplication.shared.delegate = fixture
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
