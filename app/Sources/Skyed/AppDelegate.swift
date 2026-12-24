import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
  func application(_: NSApplication, open urls: [URL]) {
    for url in urls {
      do {
        try Editor.open(url)
      } catch {
        let alert = NSAlert()
        alert.messageText = "“\(url.lastPathComponent)” can’t be opened."
        alert.informativeText = error.localizedDescription
        alert.runModal()
      }
    }
  }

  /// macOS calls this when Skyed starts without a file, or is clicked in the Dock without a window.
  func applicationOpenUntitledFile(_: NSApplication) -> Bool {
    openFile(nil)
    return true
  }

  @objc func openFile(_: Any?) {
    let panel = NSOpenPanel()
    panel.allowsMultipleSelection = true
    panel.begin { [self] response in
      if response == .OK { application(.shared, open: panel.urls) }
    }
  }
}
