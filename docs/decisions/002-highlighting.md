# 002: Highlighting

24 December 2026, step 3.5.

**SwiftTreeSitter alone, without Neon.** Neon's new maintainer hasn't changed its code since August 2026, and the prototype already had to replace its main class. What was left of its job is about 370 lines in `core`.

SwiftTreeSitter's own `LanguageLayer`, for code inside other code, isn't used either. It parses all paragraphs of a Markdown file as one, so a `*` in one can pair with a `*` in another, and after edits it can keep highlighting places that are no longer code.

## Dependencies

| Package | Version | License | Source of the parser |
|---|---|---|---|
| [swift-tree-sitter](https://github.com/tree-sitter/swift-tree-sitter) | 0.10.0 | BSD-3-Clause | |
| [tree-sitter](https://github.com/tree-sitter/tree-sitter), used by the one above | 0.25.10 | MIT | |
| [tree-sitter-html](https://github.com/tree-sitter/tree-sitter-html) | 0.23.2 | MIT | 0.1 MB, generated |
| [tree-sitter-javascript](https://github.com/tree-sitter/tree-sitter-javascript) | 0.23.1 | MIT | 2.5 MB, generated |
| [tree-sitter-json](https://github.com/tree-sitter/tree-sitter-json) | 0.24.8 | MIT | 46 KB, generated |
| [tree-sitter-markdown](https://github.com/tree-sitter-grammars/tree-sitter-markdown) | 0.5.4 | MIT | 4.5 MB, generated |
| [tree-sitter-rust](https://github.com/tree-sitter/tree-sitter-rust) | 0.24.2 | MIT | 6.5 MB, generated |
| [tree-sitter-typescript](https://github.com/tree-sitter/tree-sitter-typescript) | 0.23.2 | MIT | 17.6 MB, generated |

`core/Package.resolved` holds the full commits.

- **JavaScript isn't the newest.** The manifest of 0.25.0 leaves out half of the parser when another package uses it, so it doesn't link. The cost: `using` isn't highlighted as a keyword in JavaScript.
- **The queries are Skyed's own**, in `core/Sources/SkyedCore/Highlighting/Queries`. They say what gets which color. The ones that come with the parsers have mistakes, such as keys in JSON looking like any string, and would have to be copied into the app as separate files. Ours are compiled in.
- **Size:** a command-line program with all of `core` is 4.5 MB.
- **Start time:** 0.1 to 10 ms for the first file of a language, but never on the main thread.

## Memory and time

For the 5,000 characters that would be on screen of a 1 MB sample, in an optimized build on the M4 Max. One process per file, one run each. Other work was running on the Mac, so treat the times as rough.

| 1 MB sample | Memory in use | App's memory grew by | First colors | Key press |
|---|---|---|---|---|
| JSON | 27 MB | 28 MB | 48 ms | 3 ms |
| JavaScript | 36 MB | 37 MB | 75 ms | 4 ms |
| TypeScript | 40 MB | 44 MB | 81 ms | 294 ms |
| Rust | 38 MB | 39 MB | 72 ms | 5 ms |
| Markdown | 81 MB | 85 MB | 164 ms | 5 ms |
| HTML | 19 MB | 22 MB | 59 ms | 4 ms |

With 100 KB it is 3 to 12 MB, 5 to 25 ms and 1 to 3 ms. A key press here is the median of 20 that overwrite code with `x`, so the code is broken. It is the time until the new colors are known, and typing doesn't wait for it. `make check` prints the memory in use again and fails above 100 MB.

**The limit of 1 MB stays.** At 10 MB, Markdown would need about 800 MB. The limit counts bytes as UTF-8. A text that grows past it loses its colors and its parser's memory at once.

## A thread for every highlighter

Tree-sitter calls itself for every level of nesting. On Swift's shared threads, 60 KB of `{a:` over and over in a JavaScript file, or of `~~a ` in Markdown, overflowed the stack. That is a crash, and a crash loses unsaved text. So each `Highlighter` has its own thread with a stack of 256 MB. That is only reserved: macOS adds memory when it is used. The worst input found needs 16 to 32 MB at 1 MB of text.

## For step 5.1

- `Highlighter` is an actor: it works away from the main thread. Send it every edit in order, and Replace All as one edit. Then ask for the tokens of the visible text.
- Tokens can arrive after the next edit was made. Drop those, or they color the wrong characters.
- While code is broken, colors can differ from those after opening the file again, and new colors can take long, as in TypeScript above.
- A script in HTML and a code block in Markdown are parsed again every time. That is quick unless they are huge: 0.1 s for 1 MB of script.

## On screen, step 5.1

The colors are TextKit's temporary attributes. They belong to the layout, so they are never saved, copied or undone, and changing them doesn't move any text. Only the visible text gets them, and as much again before and after it.

TextKit leaves new text without a color, even in the middle of a colored word. So a typed character first gets the color of the one before it, and the parser corrects that a moment later. Without this, every key in a comment or string flickers.

Key presses in files just under 1 MB, in an optimized build on the M4 Max with a 120 Hz screen. Each is the median of 3 launches with 100 key presses, or 1 launch for JavaScript and HTML. The limit is 33 ms.

| | Rust | TypeScript | JSON | Markdown | JavaScript | HTML |
|---|---|---|---|---|---|---|
| Median | 21 ms | 21 ms | 22 ms | 22 ms | 22 ms | 22 ms |
| 95th percentile | 25 ms | 25 ms | 26 ms | 26 ms | 25 ms | 26 ms |

Rust without highlighting takes the same 21 and 25 ms. In the prototype, with Neon, it was 28 and 43 ms.

With `rust-100kb.rs`, medians of 4 launches: 271 ms until the text is visible, 53 MB, 0.05% idle CPU, and 86 ms to open another file. The app is 4.2 MB.

- A file shows its text first and gets its colors a moment later. So does a place far away that is jumped to.
- While someone types faster than the parser works, as in broken TypeScript, the old colors stay until there is a pause.
- A text that grew past 1 MB gets its colors back when an undo or a save finds it below the limit again.

## What it doesn't do

- A Markdown paragraph of over 10,000 characters stays plain. Some took 5 seconds at 38,000.
- Nonsense can keep a highlighter busy for a long time, and a parse can't be stopped: 60 KB of `<!--` in HTML or 100 KB of `[` in JSON take 8 seconds or more. Typing doesn't wait for it, there are just no new colors.
- The parsers don't mark the digits in JSON's `\u00e9` or escapes in Rust's `'\n'`. A comment or string that isn't closed yet may have no color.
- In a file with only `\r` line endings, a `//` comment in Rust colors the rest of the file.
- CSS inside HTML stays plain. It isn't on the version 1 list.
