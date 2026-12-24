import AppKit
import FileRequest

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
  func application(_: NSApplication, open urls: [URL]) {
    for url in urls {
      let request = FileRequest(url: url)  // Nil if it isn't from the `skyed` command.
      let file = request?.file ?? url
      do {
        try Editor.open(file, atLine: request?.line, canBeNew: request != nil)
      } catch {
        let alert = NSAlert()
        alert.messageText = "“\(file.lastPathComponent)” can’t be opened."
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

  private var openPanel: NSOpenPanel?

  @objc func openFile(_: Any?) {
    if let openPanel { return openPanel.makeKeyAndOrderFront(nil) }
    let panel = NSOpenPanel()
    openPanel = panel
    panel.allowsMultipleSelection = true
    panel.begin { [self] response in
      openPanel = nil
      if response == .OK { application(.shared, open: panel.urls) }
    }
  }
}
