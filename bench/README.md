# bench

Launches a Mac app 20 times and reports, for each launch:

| Reported | How |
|---|---|
| Window | Time from the launch request until a normal window of at least 100 × 100 points is on screen. It can still be empty. |
| First text | Only with `--first-text`, for our own builds. See below. |
| Another file | Only with `--first-text --then <file>`. Time from the request to open a second file in the running app until its text is on screen. Measured last. |
| Key press | Only with `--first-text --keys`. Time from a key press until it is on screen: the median of 100 in each launch. |
| Slow key | The 95th percentile of the same 100: 5 of them took longer. |
| Memory | Activity Monitor's "Memory" for the app and its helper processes, 5 seconds after the window appeared, or after the first text with `--first-text`. |
| Idle CPU | Average over the next 5 seconds, helpers included. 100% is one core. |

One extra launch comes first to warm the disk cache. It isn't counted.

```sh
make bench APP="/Applications/CotEditor.app" FILE=some.rs ARGS="--json first.json"
make bench APP="/Applications/CotEditor.app" FILE=some.rs ARGS="--json second.json"
bench/.build/release/bench compare first.json second.json
```

`compare` fails if the medians of two runs are more than 10% apart. Other options: `--runs`, `--settle` and `--idle`.

Open a newly downloaded app once by hand first, because macOS holds it back until you approve it. Then quit it: bench refuses to measure an app that is already running. Leave the Mac alone while it runs, because every launch takes the focus. If you stop bench with Ctrl-C, quit the measured app yourself. Builds and other apps skew the numbers.

## Reporting the first text

With `--first-text`, bench sets `SKYED_BENCH_FIRST_TEXT` to a file path. When the first text is on screen, the app writes `clock_gettime_nsec_np(CLOCK_UPTIME_RAW)` to that file as a decimal number. Without the variable, the app does nothing. For `--then`, it writes the file again each time the text of a newly opened file is on screen.

Skyed leaves this and the key presses to its test driver, so that none of it is in the app itself. `--driver` loads it:

```sh
make app
swift build --package-path app -c release --product Driver
make bench APP=app/.build/Skyed.app FILE=testdata/rust-1mb.rs \
  ARGS="--first-text --keys --driver $PWD/app/.build/release/libDriver.dylib"
```

## Reporting key presses

With `--keys`, bench also sets `SKYED_BENCH_KEYS` to a file path. The app types into itself, because sending keys from outside needs the Accessibility permission:

1. Once the first text is on screen, delete the last 100 characters, so that a 1 MB file stays below the limit for highlighting. Then put the cursor at the start of the line in the middle of the file.
2. From a background thread, post 100 key presses, 100 ms apart, that repeat `{"key": [1, "x`. In JSON this breaks the syntax, which is the slow case. A busy main thread must not delay the posting, or the wait would go unnoticed.
3. Then write one line per key press: when it was posted and when it was on screen, on the clock above, with a space in between.

Typing comes before the memory reading, so take memory and idle CPU from a run without `--keys`. The keyboard itself isn't included.

## Why Swift

It needs macOS calls for windows and processes, and Xcode already includes Swift. Except for the first text and key presses, which our own builds report, it measures apps from the outside, so it didn't favor either side of the bake-off.
