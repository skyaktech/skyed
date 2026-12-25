# 004: Long lines

25 December 2026, step 6.2. 10 MB of JSON on one line opens, scrolls and edits without getting stuck.

## Results

Medians on the M4 Max, optimized build. Another job's test process used one core the whole time.

| | Limit | Before | Now |
|---|---|---|---|
| Text visible, 4 launches | none for 10 MB | 2.9 s | 0.54 s |
| Memory, 4 launches | none for 10 MB | 388 MB | 113 MB |
| Key press at the start of the line, 3 launches | 33 ms | up to 1 s | 24 ms |
| Key press in the middle | 33 ms | about 0.5 s | 27 ms |
| Key press at the end | 33 ms | up to 66 ms | 24 ms |
| Slowest 5% of key presses, all three places | 33 ms | | 31 ms |

"Before" has 2 launches for opening. Its key presses are from the test build, which isn't optimized, because the optimized one was too slow for `make bench` to finish. `make bench` only types at the start of the line. For the other two places, its driver was changed for a moment.

Key presses in the 1 MB and 100 MB files and start time stayed the same.

## Why it was slow

TextKit lays out the rows that are on screen, but always up to the end of a line. Here that is all of the text.

## How it works

1. **`Typesetter` lays out a long line in parts of 4,000 units.** While AppKit looks for the end of the line, it sees a line break there. AppKit asks again until it has all the rows it needs. The last row of a part is laid out again together with the text after it, so the rows are the same as without parts. Tests compare them.
2. **Skyed lays out the rest of the line early**, a few milliseconds at a time, and waits while someone types or scrolls. It takes about 2 seconds for 10 MB. After that, jumping anywhere is fast.
3. **After an edit, Skyed lays out the changed row itself.** AppKit first looks for the start of the line, which takes about 10 ms.
4. **The line break of a file comes from the line index.** Looking for it in the text took 0.5 s here.

**Why some Objective-C:** the text with the extra line break has to be an `NSString`, and Swift can't make a subclass of it. `CutText` is 84 lines, and nothing ever saves or edits it.

**If a macOS update changes how AppKit looks for the end of a line**, `LongLinesTests` fail. Long lines get slow again or have wrong rows, but the text itself stays as it is.

## Tried and dropped

- **Asking the typesetter for fewer rows or a shorter text.** It still goes through the whole line, or hangs.
- **Marking the last row of a part as not laid out.** AppKit then throws away more than that, and with Hebrew it never finished.
- **Replacing a method of `NSTextStorage`** that goes through the line to set paragraph styles. It isn't needed after number 3.

## Still slow

- **Jumping far within about 2 seconds** after opening, after changing the window's width or after an edit far above takes about a second, the same as before.
- **In files with more than 20 million units, nothing is laid out early**, to stay within the memory limit. There every far jump into new text of a long line is slow. Typing isn't.
- **Pasting 10 MB on one line** takes about 3 seconds in the test build, about the same as before.

## Not quite the same

Every part gets the direction of its line, from right to left or left to right. But in text that mixes both, AppKit also looks at the letters before a number or a bracket, and at the start of a part there are none. In random mixes of Hebrew and English words, 2 of 1,000 rows then had a word or number in another order on screen. In JSON with Hebrew and Arabic values it was none of 12,000 rows. The text itself and the ends of the rows were always the same.
