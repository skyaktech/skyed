# Swift prototype

Throwaway code for the bake-off in [PLAN.md](../../PLAN.md): AppKit, NSTextView, SwiftTreeSitter and Neon. No tests and no polish. Step 2.3 keeps this or the Rust one.

```sh
prototypes/swift/build.sh
open -a "$PWD/prototypes/swift/.build/SkyedSwift.app" testdata/rust-100kb.rs
make bench APP=prototypes/swift/.build/SkyedSwift.app FILE=testdata/json-100mb.json ARGS="--first-text"
```

It opens, shows, scrolls, edits and saves UTF-8 files, and highlights `.rs` and `.json` up to 1 MB. It refuses any other encoding. It saves over changes made by other apps without asking: that comes in step 4.3.

**First text:** the app draws the window, waits for the next screen refresh, and reports when that refresh shows. The Rust prototype should use the same rule, or the start times can't be compared.

## What we learned

- **TextKit 1 copes with 100 MB**, so it is the default. Two settings matter: lay out only what is visible, and remove the text container's default height of 10 million points. With that default, the second half of a 100 MB file is blank.
- **TextKit 2** also opens, edits and saves 100 MB, but Page Down does nothing in this setup. To try it: `defaults write tech.skyak.skyed.prototype-swift textkit 2`. To go back: `defaults delete tech.skyak.skyed.prototype-swift`.
- **NSDocument costs about 35 MB.** Soon after a file opens, it starts macOS's helper processes for the open and save dialogs. Without it, those start only when a dialog is needed, but the app has to track unsaved changes itself.
- **Load big files in pieces.** Setting 100 MB of text at once left about 110 MB of extra memory behind.
- **Typing is slower while the syntax is broken.** Neon parses on the main thread. In the middle of a 1 MB JSON file, a key press took about 5 ms of work in valid JSON, but 14 to 36 ms after edits that broke it. The limit is 33 ms, including the screen.
- **Scroll position is an estimate** in big files, because the height of text that hasn't been laid out is a guess.
