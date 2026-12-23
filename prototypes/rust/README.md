# Rust prototype

Throwaway code for the bake-off in [PLAN.md](../../PLAN.md): GPUI Kit, which includes GPUI and a code editor, with no language servers. No tests and no polish. Step 2.3 keeps this or the Swift one.

```sh
make -C prototypes/rust
open -a "$PWD/prototypes/rust/target/SkyedRust.app" testdata/rust-100kb.rs
make bench APP=prototypes/rust/target/SkyedRust.app FILE=testdata/json-100mb.json ARGS="--first-text"
```

To see its log, run `prototypes/rust/target/SkyedRust.app/Contents/MacOS/skyed-prototype-rust <file>` instead of `open`.

It opens, shows, scrolls, edits and saves UTF-8 files, and highlights `.rs` and `.json` up to 1 MB. It refuses any other encoding. It saves over changes made by other apps, and closes with unsaved changes, without asking: that comes in step 4.3.

**First text:** the app draws and presents the window, waits for the next screen refresh, and reports when that refresh shows. The Swift prototype uses the same rule. macOS sends no refreshes to a window that is completely covered, so keep it in front.

## What we learned

- **100 MB takes 1.1 to 1.5 GB of memory; the limit is 500 MB.** The editor keeps a record of about 165 bytes for every line, even with wrapping off, and `json-100mb.json` has 5.7 million lines. About 460 MB of the 1.5 GB is a freed list that macOS's allocator holds on to, but the rest alone is about twice the limit. There is no setting for this: it needs a change to GPUI Kit's editor.
- **Otherwise 100 MB works.** It opens in under half a second, and typing and scrolling respond within one 60 Hz frame.
- **The cursor doesn't blink, on purpose.** While GPUI draws, the graphics driver holds about 225 MB, and frees it once drawing stops. A blinking cursor redraws twice a second, so memory with a 100 KB file stays near 290 MB instead of 61 MB. It still rises to that while you type or scroll. The other engine that GPUI Kit offers, `gpui-fast`, does the same.
- **GPUI Kit describes its editor** as handling "up to about 50K lines", less than the 200,000 it advertises.
