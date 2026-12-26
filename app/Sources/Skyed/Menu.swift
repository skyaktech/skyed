import AppKit

@MainActor func makeMenu() -> NSMenu {
  let menu = NSMenu()
  @discardableResult func add(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
    let submenu = NSMenu(title: title)
    submenu.items = items
    let item = NSMenuItem()
    item.submenu = submenu
    menu.addItem(item)
    return submenu
  }
  // Items without a target go to whatever has the focus. A capital letter means Shift.
  func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
    NSMenuItem(title: title, action: action, keyEquivalent: key)
  }
  func optionItem(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
    let item = item(title, action, key)
    item.keyEquivalentModifierMask = [.command, .option]
    return item
  }

  add(
    "Skyed",
    [
      item("About Skyed", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
      .separator(),
      item("Hide Skyed", #selector(NSApplication.hide), "h"),
      item("Quit Skyed", #selector(NSApplication.terminate), "q"),
    ])
  add(
    "File",
    [
      item("Open…", #selector(AppDelegate.openFile), "o"),
      .separator(),
      item("Close", #selector(NSWindow.performClose), "w"),
      item("Save", #selector(Editor.saveFile), "s"),
      item("Save As…", #selector(Editor.saveFileAs), "S"),
    ])
  add(
    "Edit",
    [
      item("Undo", Selector(("undo:")), "z"),
      item("Redo", Selector(("redo:")), "Z"),
      .separator(),
      item("Cut", #selector(NSText.cut), "x"),
      item("Copy", #selector(NSText.copy(_:)), "c"),
      item("Paste", #selector(NSText.paste), "v"),
      item("Select All", #selector(NSText.selectAll), "a"),
      .separator(),
      item("Find…", #selector(Editor.find), "f"),
      item("Find Next", #selector(Editor.findNext), "g"),
      item("Find Previous", #selector(Editor.findPrevious), "G"),
      optionItem("Match Case", #selector(Editor.toggleCase), "c"),
      optionItem("Regular Expression", #selector(Editor.toggleRegex), "r"),
      item("Replace All", #selector(Editor.replaceAll), "\r"),
      .separator(),
      item("Go to Line…", #selector(Editor.goToLine), "l"),
    ])
  let nextTab = item("Show Next Tab", #selector(Editor.showNextTab), "\t")
  nextTab.keyEquivalentModifierMask = .control
  // Tab with Shift is another character. AppKit would also take "\t" with Shift for Tab without it.
  let previousTab = item("Show Previous Tab", #selector(Editor.showPreviousTab), "\u{19}")
  previousTab.keyEquivalentModifierMask = [.control, .shift]
  // macOS adds the open windows at the end, also the minimized ones.
  NSApp.windowsMenu = add(
    "Window",
    [
      item("Minimize", #selector(NSWindow.performMiniaturize), "m"),
      item("Zoom", #selector(NSWindow.performZoom), ""),
      .separator(),
      nextTab, previousTab,
      item("Move Tab to New Window", #selector(NSWindow.moveTabToNewWindow), ""),
      item("Merge All Windows", #selector(Editor.mergeWindows), ""),
    ])
  return menu
}
