# 006: Accessibility and input

26 December 2026, step 6.4.

## VoiceOver

AppKit does most of it. Skyed adds these:

- **Names** for the text and every control.
- **Search results are announced**, because the focus stays in the find bar.
- **Lines of large files.** To number the rows on screen, AppKit lays out all text before the cursor. In a 100 MB file, one question from VoiceOver blocked the window for more than 10 seconds, and Skyed then used 1.1 GB. Now that takes less than 50 ms, and Skyed uses 257 MB.

In texts above 250,000 UTF-16 units, VoiceOver therefore reads a line of the file and not a row on screen. If that line is longer than 10,000 units, it reads only the row with the cursor. So "read all" skips parts of such lines.

## Keyboard

Tab reaches every control in the find bar if "Keyboard navigation" is on in System Settings. It is off by default, so everything also has a key or a menu item. `Control-F2` opens the menus.

| What | Key |
|---|---|
| Match Case | Option-Command-C |
| Regular Expression | Option-Command-R |
| Replace, in the "Replace With" field | Return |
| Replace All, while the find bar has the focus | Command-Return |
| Save Anyway, if another app changed the file | Option-Command-S |
| Minimize | Command-M |
| Zoom, Move Tab to New Window, Merge All Windows | Window menu |

Reordering tabs still needs a mouse. Moving a tab to a new window and merging puts it at the end.

Save Anyway isn't Command-S, because pressing that twice would overwrite the other app's changes.

## Input methods

Accents, emoji, Japanese, Chinese, Korean and Vietnamese already worked, in the text and in the find bar. Now tests cover them.

**`NSAutoFillRequiresTextContentTypeForOneTimeCodeOnMac` in `Info.plist`** keeps macOS from offering codes from text messages in Skyed. It took the field of Go to Line for one, and sometimes that crashed Skyed when the dialog closed, with all unsaved text. Going to a line again and again crashed 4 of 60 launches without this key, and none of 96 with it. Each launch did it 12 times. Skyed has no fields for codes.

## What the tests can't check

- **How it sounds.** They ask Skyed the same questions as VoiceOver, but don't run it.
- **Real input methods.** They call the same methods as those do. Switching to a real one would change the keyboard of whoever runs the tests.
- **The "Keyboard navigation" setting.** They let buttons take the focus, as the setting does.
