import AppKit

// Throwaway prototype for step 2.1. See README.md in this folder.

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
  func application(_: NSApplication, open urls: [URL]) {
    for url in urls {
      do { try Editor.open(url) } catch { NSAlert(error: error).runModal() }
    }
  }

  // Files from Finder and `open` have arrived by now. This adds one given to the program itself.
  func applicationDidFinishLaunching(_: Notification) {
    guard Editor.all.isEmpty else { return }
    let path = CommandLine.arguments.dropFirst().first { !$0.hasPrefix("-") }
    guard let path else {
      print("usage: SkyedSwift <file>")
      exit(2)
    }
    application(.shared, open: [URL(filePath: path)])
    if Editor.all.isEmpty { exit(1) }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }

  func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
    Editor.all.allSatisfy { $0.windowShouldClose($0.window) } ? .terminateNow : .terminateCancel
  }

}

@MainActor func makeMenu() -> NSMenu {
  let menu = NSMenu()
  func add(_ title: String, _ items: [(String, Selector, String)]) {
    let submenu = NSMenu(title: title)
    for (name, action, key) in items {
      submenu.addItem(withTitle: name, action: action, keyEquivalent: key)
    }
    let item = NSMenuItem()
    item.submenu = submenu
    menu.addItem(item)
  }
  add("Skyed", [("Quit", #selector(NSApplication.terminate), "q")])
  add(
    "File",
    [
      ("Close", #selector(NSWindow.performClose), "w"),
      ("Save", #selector(Editor.saveFile), "s"),
    ])
  add(
    "Edit",
    [
      ("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"),
      ("Cut", #selector(NSText.cut), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
      ("Paste", #selector(NSText.paste), "v"),
      ("Select All", #selector(NSText.selectAll), "a"),
    ])
  return menu
}

// Double space to period and automatic capitals have no switch on NSTextView.
UserDefaults.standard.set(false, forKey: "NSAutomaticPeriodSubstitutionEnabled")
UserDefaults.standard.set(false, forKey: "NSAutomaticCapitalizationEnabled")

let delegate = AppDelegate()
let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.delegate = delegate
app.mainMenu = makeMenu()
app.run()
