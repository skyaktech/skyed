# bench

Launches a Mac app 20 times and reports, for each launch:

| Reported | How |
|---|---|
| Window | Time from the launch request until a normal window of at least 100 × 100 points is on screen. It can still be empty. |
| First text | Only with `--first-text`, for our own builds. See below. |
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

With `--first-text`, bench sets `SKYED_BENCH_FIRST_TEXT` to a file path. When the first text is on screen, the app writes `clock_gettime_nsec_np(CLOCK_UPTIME_RAW)` to that file as a decimal number. Without the variable, the app does nothing.

## Why Swift

It needs macOS calls for windows and processes, and Xcode already includes Swift. It measures apps from the outside, so it doesn't favor either side of the bake-off.
