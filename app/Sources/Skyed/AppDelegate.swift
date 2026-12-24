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

  /// AppKit counts minimized windows as open, but not the Open dialog.
  func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
    openPanel == nil
  }

  func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
    guard Editor.hasUnsavedChanges() else { return .terminateNow }
    // If it was told to quit from outside, the question could be behind another app. Plain
    // `activate()` does nothing then.
    if !app.isActive { app.activate(ignoringOtherApps: true) }
    Editor.askToCloseAll { app.reply(toApplicationShouldTerminate: $0) }
    return .terminateLater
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
