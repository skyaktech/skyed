import AppKit

// NSTextView has no switches for these two. Nothing may change the text except the person typing.
for key in ["NSAutomaticPeriodSubstitutionEnabled", "NSAutomaticCapitalizationEnabled"] {
  UserDefaults.standard.set(false, forKey: key)
}
NSWindow.allowsAutomaticWindowTabbing = false  // Tabs come in step 5.4.

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.mainMenu = makeMenu()
app.run()
