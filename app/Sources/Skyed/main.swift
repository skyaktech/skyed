import AppKit

// NSTextView has no switches for these two. Nothing may change the text except the person typing.
for key in ["NSAutomaticPeriodSubstitutionEnabled", "NSAutomaticCapitalizationEnabled"] {
  UserDefaults.standard.set(false, forKey: key)
}
// Editor makes the tabs, so that they don't depend on a setting of macOS.
NSWindow.allowsAutomaticWindowTabbing = false

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.mainMenu = makeMenu()
app.run()
