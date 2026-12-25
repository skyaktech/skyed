# 003: Big files

25 December 2026, step 6.1. A 100 MB file opens, scrolls, edits and saves within the limits in [PLAN.md](../../PLAN.md).

## Results

Medians on the M4 Max, optimized build. Another job's test process used one core the whole time.

| | Limit | JSON | Rust |
|---|---|---|---|
| First screen visible, 4 launches | 2 s | 812 ms | 801 ms |
| Memory, 4 launches | 500 MB | 267 MB | 258 MB |
| Key press, 3 launches | 33 ms | 23 ms | 23 ms |
| Slowest 5% of key presses | 33 ms | 27 ms | 27 ms |

**The memory limit also applies while typing, scrolling and saving.** Step 2.3 left that open. macOS keeps up to 230 MB of graphics memory while an app draws, and with that Skyed used 493 MB in the JSON file.

The plan has no limits for scrolling and saving. In JSON, a small scroll takes 1 ms. Saving blocks the window for 0.2 s. That stays, because nobody can edit the text while it is being saved.

## Two changes

**1. `MallocLargeCache=0` in `Info.plist`.** After a large block is freed, macOS's allocator keeps it for the next one. That was 215 MB after opening a file, and after deleting everything, undo and saving, Skyed held 953 MB. `malloc_zone_pressure_relief` frees none of it.

- Apple doesn't document this setting, so a macOS update could end it. Then `BigFilesTests` fails, and Skyed uses more memory, but nothing else breaks.
- It only works if macOS launches the app, as Finder, the Dock and the `skyed` command do.
- Start time and key presses in small files stayed the same.

**2. Skyed checks the fonts early.** AppKit looks at every character up to the one it shows, to find those that need another font. In 100 MB that takes a second, so dragging the scroll bar got stuck for up to 0.3 s at a time. Skyed now does this after opening, a few milliseconds at a time, and waits while someone types or scrolls.

## Still slow

- **Undo of deleting all 100 MB** takes about a second, because AppKit selects the text again and checks all of it at once.
- **100 MB of Japanese with emoji:** dragging the scroll bar far takes 2 to 4 s, the same as before this step. Typing and small scrolls are fine.
- **Replace All with 5.6 million matches** uses up to 1.9 GB for a moment, and 454 MB after that.
