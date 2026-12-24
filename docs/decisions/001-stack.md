# 001: Swift or Rust

24 December 2026, step 2.3. The rules are in [PLAN.md](../../PLAN.md), under "The bake-off".

**Winner: Swift.** AppKit and NSTextView with TextKit 1, with SwiftTreeSitter and Neon for highlighting. It is within every limit. Rust with GPUI Kit is out under rule 1: with a 100 MB file it uses two to three times the memory limit.

## Results

| | Target | Limit | Swift | Rust |
|---|---|---|---|---|
| Start with a 100 KB file | 200 ms | 400 ms | 239 ms | 299 ms |
| Open another file while running | 100 ms | 200 ms | 87 ms | 112 ms |
| Key press, slowest of six files | 16 ms | 33 ms | 28 ms | 16 ms |
| Memory, 100 KB file | 80 MB | 120 MB | 50 MB | 60 MB |
| Idle CPU | 0% | 0.5% | 0.08% | 0.06% |
| App size | 20 MB | 30 MB | 2 MB | 15 MB |
| Open a 100 MB file, Rust / JSON | 1 s | 2 s | 544 / 549 ms | 420 / 472 ms |
| Memory, 100 MB file, Rust / JSON | 350 MB | 500 MB | 347 / 346 MB | **1,124 / 1,468 MB** |
| **Score**, lower is better | | | **1.82** | 2.24 |

Medians of 20 launches with the 100 KB file and 10 with each 100 MB file. A key press is the median of 5 launches with 100 key presses each. The Mac was an M4 Max with a 120 Hz screen. No builds or tests were running. Groups of 5 launches were repeated if someone used the Mac, or if other programs together used more than 2.5 cores for longer than a moment.

Key presses in every file, median / 95th percentile, in ms:

| | Rust 100 KB | JSON 100 KB | Rust 1 MB | JSON 1 MB | Rust 100 MB | JSON 100 MB |
|---|---|---|---|---|---|---|
| Swift | 20 / 24 | 20 / 27 | 28 / **43** | 23 / 33 | 22 / 25 | 23 / 25 |
| Rust | 16 / 19 | 16 / 19 | 16 / 19 | 16 / 19 | 15 / 19 | 15 / 18 |

## What to know about this result

- **Swift was fixed twice during this step; Rust wasn't.**
  1. Neon's ready-made highlighter restyled most of a 1 MB JSON file on some key presses, which froze the app for about 440 ms. The prototype now styles only the visible text.
  2. In the first full measurement, Swift then took 41 ms per key press in 1 MB of Rust, over the limit, so both prototypes were out. Neon parsed the file before the typed character was drawn. The prototype now parses just after. The rules don't say whether a prototype may be fixed and measured again. Nebojsa accepted it, and all of Swift was measured again. The table shows the second measurement for Swift and the first for Rust.
- **Rust's miss has no such fix.** GPUI Kit's editor keeps about 165 bytes for every line and has no setting for it, so it would need a change to GPUI Kit itself.
- **Rust is better at key presses.** Swift passes on the median, but in 1 MB of Rust its slowest 5% take 43 ms or more, over the limit.
- **Memory goes over the limit while typing, in both.** Right after 100 key presses, Swift held about 280 MB with a 100 KB file and 580 MB with a 100 MB file, and Rust 290 MB and up to 1,700 MB. About 230 MB of that is graphics memory that macOS keeps while an app draws. Swift was back to 42 MB and 347 MB within a second. The limits are measured 5 seconds after a file opens, so this doesn't count against either.
- **Key presses are timed by the apps themselves**, because sending keys from outside needs the Accessibility permission. Recordings of the screen showed the characters 4 to 10 ms earlier than either app reported, so the real times are a little better.

## For later steps

- **3.5 and 5.1:** parse away from the main thread. That is the way to bring down the slowest key presses, and step 5.1 needs it to stay within the limit.
- **3.5 and 5.1:** after edits that badly break Rust code, some characters keep a different color than after opening the file again. It comes from how the parser recovers from errors. A typed character can also be uncolored for one frame.
- **6.1:** decide whether the 100 MB memory limit also applies while typing.
- **Neon is a risk.** Its new maintainer, `slsrepo`, hasn't changed its code since the handover in August 2026, and the prototype already replaces its main class. Decide in step 3.5 whether to use SwiftTreeSitter alone. That one is active and belongs to the tree-sitter organization.

To measure the Rust prototype again, check out commit `adcb078`.
