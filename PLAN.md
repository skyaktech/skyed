# Skyed: plan

Skyed is a small, fast text editor for the Mac: Notepad with syntax highlighting. Open a file, read it, change a few lines, save, close.

- **Name:** Skyed, from Skyak Tech plus `ed`, the original Unix editor. The command is `skyed`.
- **License:** MIT, copyright Skyak Tech
- **Bundle ID:** `tech.skyak.skyed`
- **Runs on:** macOS 27 or newer, Apple silicon only
- **Progress:** the ticked boxes under [Steps](#steps)

## What version 1 does

- Opens, edits and saves files, with undo and Save As
- Highlights JSON, JavaScript, TypeScript, Rust, Markdown and HTML
- Shows line numbers and can go to a line
- Finds and replaces, including with regular expressions
- Has tabs, and light and dark themes that follow macOS
- Handles files up to 100 MB (highlighting switches off above 1 MB)
- Opens files from the terminal: `skyed file.rs` or `skyed file.rs:42`
- Runs as one app, and quits when the last window closes

**Left out on purpose:** autocomplete, AI, language servers, formatting, Git, project folders, plugins, a terminal, Markdown preview, auto-save, session restore, telemetry and any network access.

If a feature isn't on the version 1 list, the answer is no until 1.0 ships.

## Speed and memory targets

Frozen on 23 December 2026, after step 1.3 measured real apps. The starting values stayed as they were: Moped, the leanest of the three, is within every limit that step could measure.

| What | Target | Limit |
|---|---|---|
| Start with a 100 KB file, until its text is visible | 200 ms | 400 ms |
| Open another file while Skyed is running | 100 ms | 200 ms |
| Key press until it shows on screen, any file size | 16 ms | 33 ms |
| Memory with one 100 KB file open | 80 MB | 120 MB |
| CPU when idle | 0% | 0.5% |
| App size on disk | 20 MB | 30 MB |
| Open a 100 MB file, until the first screen is visible | 1 s | 2 s |
| Memory with a 100 MB file open | 350 MB | 500 MB |

**Measured in step 1.3** on your Mac, with `testdata/rust-100kb.rs` open. Medians of 20 launches, first run / second run, helper processes included:

| App | Window appears | Memory | Idle CPU |
|---|---|---|---|
| Moped 3.0.2 | 353 / 355 ms | 94 / 94 MB | 0.14 / 0.14% |
| Zed Preview 1.34.0 | 361 / 363 ms | 463 / 463 MB | 2.52 / 2.57% |
| CotEditor 7.2.1 | 680 / 688 ms | 184 / 184 MB | 0.22 / 0.24% |

A window can appear before its text does, so these start times flatter the three apps compared with the first row above. Memory is read 5 seconds after the window appears.

**Why highlighting stops at 1 MB:** in a test for this plan, tree-sitter (the parser Zed uses) needed 28 to 78 times the file's size in memory. That was about 28x for JSON, 41x for Rust, 49x for TypeScript and 78x for Markdown. A 100 MB JSON file took 2.8 GB and 11 seconds. The test used generated files on Linux. Step 3.5 measured it again on your Mac with the 1 MB samples: 27x for JSON, 38x for Rust, 40x for TypeScript and 81x for Markdown, so the limit stays. See [002-highlighting.md](docs/decisions/002-highlighting.md).

## Swift or Rust: the bake-off

**Winner: Swift.** Decided in step 2.3, see [001-stack.md](docs/decisions/001-stack.md). The rest of this section is how it was decided.

Build the same tiny prototype in both, measure them, keep one and delete the other.

Each prototype does only this: open a file from the terminal, show it, scroll, edit, save, highlight Rust and JSON, and log when the first text appears. They are throwaway code, so no tests and no polish. If one still can't be measured after three sessions, it loses.

| | Swift | Rust |
|---|---|---|
| **Built with** | AppKit and NSTextView, with SwiftTreeSitter and Neon for highlighting | GPUI Kit, which includes GPUI and a code editor, with language servers off |
| **In its favor** | macOS provides undo, tabs, save dialogs, accented input and accessibility | You already use Rust; the code editor is ready-made; UI tests can run without a screen |
| **Main risk** | How NSTextView copes with 100 MB. Neon's author also hasn't found a way to avoid flicker while typing with TextKit 2, Apple's newer text engine | GPUI is pre-1.0, so updates can break things. The editor is advertised for 200,000 lines, and a 100 MB JSON file can have 8 million |
| **Licenses** | MIT and BSD | Apache-2.0 and MIT |

In Swift, try NSTextView with TextKit 1 first, then TextKit 2. Try CodeEditTextView (MIT) only if both fail at 100 MB.

**How to decide.** These rules are fixed before measuring:

1. A prototype that misses any limit in the table is out.
2. If both pass, the lower score wins, even if it's close. Score = start time ÷ its target + memory with a 100 KB file ÷ its target.
3. If neither handles 100 MB, ignore those two rows and apply rules 1 and 2 to the rest. Version 1 then ships with a lower size limit, and 100 MB becomes its own milestone after 1.0.
4. If neither passes the rest, stop. Use Moped or Zed instead, or contribute to Moped.

## How the code is organized

```
skyed/
  core/             no windows: loading, saving, lines, find, highlighting
  app/              windows, tabs, text view, find bar, themes
  cli/              the skyed command
  bench/            measures start time and memory of any Mac app
  testdata/         sample files, made by a script
  docs/decisions/   one short note per big decision
  .claude/          the /step command for Claude Code
```

- `core` never uses UI code, so most tests run in seconds.
- **Never lose or change someone's text.** Saving writes a new file and then swaps it in. A file that wasn't edited saves back byte for byte the same.
- Dependencies are pinned to an exact version, or to a commit if there is no release.

## Tests

| Part | How it's tested | Requirement |
|---|---|---|
| Loading and saving | Unit tests, random-input tests | 100% of lines |
| Rest of `core` | Unit tests, random-input tests | 90% of lines |
| `app` and `cli` | The ten flows below, end to end | All pass; no percentage |
| Speed and memory | `make bench` on your Mac | Within the limits above |

Coverage shows which code ran, not whether a test would catch a bug. Step 6.3 checks that separately.

**The ten flows**

1. Open from the terminal, edit, save, reopen: the change is there.
2. A second `skyed` call uses the running app: one Dock icon.
3. Closing the last window quits the app.
4. Closing with unsaved changes asks first.
5. If another app changed the file, Skyed asks before overwriting it.
6. Save As with a new extension switches the highlighting.
7. Undo all the way back gives the original text.
8. Replace All, then one undo, restores everything.
9. Switching between two tabs keeps each one's cursor and undo history.
10. A `.ts` file opens as TypeScript, although macOS treats `.ts` as a video format.

**CI:** GitHub Actions on the `xcode-27` runner, which has macOS 27, Apple silicon, Xcode 27 and Rust. Its timings are noisy, so CI fails only on big jumps in speed or memory. The real numbers come from your Mac.

It runs all of `make check` on every pull request and on `main`, split over four Macs at once, and a pull request can only be merged once that passes. It was paused from 25 December 2026 until 1.0 was out.

Another workflow tries every download, see [007-releases.md](docs/decisions/007-releases.md). `make release` starts it.

## How we work

One step is one Claude session and one small pull request. A new session knows only what's in the repository, so this file is the shared memory.

1. **You start it.** Run `claude agents`, type `/step 3.2` and press Enter. The step runs in the background, in its own copy of the repository. To follow a step closely, type `/step 3.2` in a normal `claude` session instead.
2. **Claude builds it.** It turns "Done when" into tests, shows them failing, and writes code until `make check` passes (formatting, lint, tests, coverage).
3. **Claude gets it checked.** A subagent that didn't write the code compares the change with this plan. Then Claude opens a pull request, which also ticks the step's box.
4. **You approve it.** Read the diff, try the app by hand, and merge. Claude never merges.

### Run order

Merge everything in one row before starting the next.

| Row | Steps | How |
|---|---|---|
| 1 | 0.1 | You, by hand. Tick the box yourself. |
| 2 | 1.1 | Alone. `/step` doesn't exist yet, so ask: "Read PLAN.md. Do step 1.1 only." |
| 3 | 1.2, 1.3 | Together |
| 4 | 2.1, 2.2 | Together, in `prototypes/swift` and `prototypes/rust` |
| 5 | 2.3 | Claude measures, you confirm the winner |
| 6 | 3.1 | Alone, because the rest of `core` builds on it |
| 7 | 3.2, 3.3, 3.4, 3.5 | Two or three at a time |
| 8 | 4.1, then 4.2, then 4.3 | One at a time. Then use the app for a week. |
| 9 | 5.1, then 5.2, 5.3, 5.4, 5.5 | One at a time, because they all change the same window |
| 10 | 6.1, then 6.2 | One at a time. 6.3 can run alongside. |
| 11 | 6.4 | Alone |
| 12 | 7.1, 7.2 | Together |
| 13 | 7.3, then 7.4 | One at a time. You publish. |
| 14 | 8.1 | After 1.0. |
| 15 | 8.2 | After 8.1. |

### The /step command

Step 1.1 saves this as `.claude/skills/step/SKILL.md`:

```markdown
---
name: step
description: Build one step from PLAN.md and open a pull request
argument-hint: [step number]
disable-model-invocation: true
---

Do step $ARGUMENTS from PLAN.md, and nothing else.

1. Run `git fetch origin`, then start a branch from `origin/main`.
2. Read PLAN.md and CLAUDE.md. If a step in an earlier row of "Run order" isn't ticked, stop and tell me.
3. Turn the step's "Done when" into tests. Run them and show that they fail. Skip this for the prototypes in 2.1 and 2.2.
4. Write code until `make check` passes. Follow the rules in PLAN.md.
5. Have a subagent compare the diff with the step: is every requirement met and tested? Tell it to skip style. Fix the real gaps.
6. Tick the step's box, commit, push and open a pull request. Include the commands you ran and their output.
7. Stop. Don't merge, and don't start another step.

If "Done when" can't be met as written, stop and ask. Don't change it yourself.
```

### Rules

- Two or three sessions at once is plenty, because you review every one.
- Take the measurements that decide something (1.3, 2.3 and the end of each milestone) with no other session running. Builds in the background skew the numbers.
- If a limit is broken, fixing it is the next step.
- If a step passes about 400 changed lines, split it.
- After two failed attempts at the same fix, undo them and rethink the approach.
- Scope changes go in this file before any code is written.
- A new dependency needs a short note in `docs/decisions/`: its license, size, and cost in start time and memory.
- Never copy code from Moped, Zed's editor or STTextView. They are GPL and Skyed is MIT. Studying how they behave is fine.

## Steps

### Milestone 0: check it's worth building

- [x] **0.1 Try Moped.** It's free, open source and close to this list, but it stops at 16 MB files and highlights only up to 256 KB. Use it on your usual files for a few days.
  *Done when:* you've noted how fast it feels, its memory in Activity Monitor, and what's missing.

**Stop here if Moped is good enough.** If not, what's missing goes at the top of Skyed's README.

### Milestone 1: groundwork

Before you start, your Mac needs macOS 27 and Xcode 27. Check with `sw_vers` and `xcodebuild -version`.

- [x] **1.1 Repository.** License, README, CLAUDE.md, this plan, `make check`, CI, and the `/step` command. Git ignores `.claude/worktrees/`.
  *Done when:* a placeholder test passes in CI on macOS 27, `main` accepts only pull requests with passing CI, and `/step` shows up in a new session.
- [x] **1.2 Sample files.** Six languages at 100 KB, 1 MB and 2 MB; JSON and Rust at 16 MB and 100 MB; 10 MB of JSON on one line; every line ending; UTF-8 with and without BOM; UTF-16; emoji; an empty file; a binary file.
  *Done when:* `make testdata` produces identical files on every run.
- [x] **1.3 Measuring tool.** Launches any Mac app 20 times and reports time until its window appears, memory with helper processes, and idle CPU. Our own builds also report when the first text appears.
  *Done when:* two runs agree within 10% for Zed Preview, CotEditor and Moped. Then freeze the targets.

### Milestone 2: bake-off

- [x] **2.1 Swift prototype.**
  *Done when:* `make bench` measures it, including at 100 MB.
- [x] **2.2 Rust prototype.**
  *Done when:* the same.
- [x] **2.3 Decide.** Apply the rules above.
  *Done when:* the results are in `docs/decisions/001-stack.md`, the loser is deleted, and this plan names the winner.

### Milestone 3: core, no window yet

- [x] **3.1 Loading.** UTF-8, UTF-16, all line endings, missing final newline, empty files. Refuses binary files. Any other encoding opens read-only with a warning, so it can't be damaged.
  *Done when:* loading then saving gives identical bytes for every text sample.
- [x] **3.2 Saving.** Keeps permissions, extended attributes and symlinks.
  *Done when:* tests pass for being killed mid-save, a full disk, a read-only file, a missing folder, and a file that changed on disk.
- [x] **3.3 Lines.** Converts between a position and a line number.
  *Done when:* after 10,000 random edits, the answers match a full recount.
- [x] **3.4 Find and replace.** Plain text, match case, regular expressions with groups.
  *Done when:* it's correct around emoji and accents, a bad pattern gives a clear error, and a slow pattern can be cancelled.
- [x] **3.5 File types and highlighting.** Picks the language from the file extension.
  *Done when:* results match saved examples for all six languages, highlighting stays off above 1 MB, and memory is re-measured on your Mac.

### Milestone 4: first usable version (0.1)

- [x] **4.1 One window.** Open, edit, undo, save, Save As.
  *Done when:* flows 1 and 7 pass.
- [x] **4.2 The `skyed` command.** Includes `file:line` and names that don't exist yet.
  *Done when:* flow 2 passes, and ten calls in a row leave one Dock icon.
- [x] **4.3 No surprises.**
  *Done when:* flows 3, 4 and 5 pass.

**Use it for all your quick edits for a week.** Fix what annoys you before adding features.

### Milestone 5: version 1 features

- [x] **5.1 Highlighting on screen.**
  *Done when:* flows 6 and 10 pass, and typing in a 1 MB file stays within the limit with no flicker.
- [x] **5.2 Line numbers and go to line.**
  *Done when:* numbers stay right when long lines wrap, and in a file with 8 million lines.
- [x] **5.3 Find and replace bar.**
  *Done when:* flow 8 passes, and searching 100 MB doesn't freeze the window.
- [x] **5.4 Tabs.**
  *Done when:* flow 9 passes.
- [x] **5.5 Themes.**
  *Done when:* they switch with macOS while Skyed is running, and all text has at least 4.5:1 contrast.

### Milestone 6: big files and rough edges

- [x] **6.1 Big files.**
  *Done when:* a 100 MB file opens, scrolls, edits and saves within the limits.
- [x] **6.2 Long lines.**
  *Done when:* 10 MB of JSON on one line stays responsive.
- [x] **6.3 Tougher tests.** Fuzzing feeds in random files. Mutation testing breaks the code on purpose to see if a test notices.
  *Done when:* an hour of fuzzing loading, saving and find causes no crash, and every mutation in the loading and saving code is caught or explained.
- [x] **6.4 Accessibility and input.**
  *Done when:* VoiceOver reads the text and controls, everything works from the keyboard, and accents, emoji and Asian input methods work.

### Milestone 7: release 1.0

- [x] **7.1 Project page.** Icon, README with measured numbers, contributing guide, third-party licenses.
  *Done when:* someone new can build Skyed from the README alone.
- [x] **7.2 Release builds.** One command on your Mac builds the app, signs it, lets Apple check it and uploads it as a draft release. CI opens the download on a clean Mac.
  *Done when:* the download opens on a Mac that has never had Skyed.
- [x] **7.3 Homebrew.** Your own tap first.
  *Done when:* `brew install` works on a clean Mac.
- [x] **7.4 Publish 1.0.**
  *Done when:* every limit is met, there are no known bugs that lose text, and `try-homebrew.yml` passes.

### Milestone 8: after 1.0

- [x] **8.1 TOML and YAML highlighting.**
  *Done when:* `.toml`, `.yaml` and `.yml` highlight keys, strings, numbers, booleans and comments on open, edit and Save As. Results match saved examples, highlighting stays off above 1 MB, and the existing performance limits and `make check` pass.
- [x] **8.2 Shell, Python, CSS and Swift highlighting.**
  *Done when:* `.sh`, `.bash`, `.zsh`, `.py`, `.pyi`, `.pyw`, `.css` and `.swift` highlight on open, edit and Save As. Results match saved examples, highlighting stays off above 1 MB, and the existing performance limits and `make check` pass.

**Maybe later:** `.jsx`, `.tsx`, a word wrap switch, more themes, simple highlighting for files over 1 MB.

## Still to decide

| Decision | Needed by | What to know |
|---|---|---|
| Final check on the name | 7.4 | In use since step 1.1. No editor, Homebrew package or sizeable GitHub project called Skyed turned up. On 26 December 2026, neither did Apple's App Store search or a web search. The official trademark registers are still to check: [USPTO](https://tmsearch.uspto.gov), [EUIPO](https://euipo.europa.eu/eSearch/). |
| Homebrew's main list | After 1.0 | If you submit your own app, it needs 225 stars, 90 forks or 90 watchers. |
