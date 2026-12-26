# 005: Tougher tests

26 December 2026, step 6.3. Two tools of our own in `core` and `scripts`, no new dependencies.

## Fuzzing: `make fuzz`

Feeds random input to loading, saving and find, all three at once. It takes 10 minutes, and `make fuzz SECONDS=3600` an hour, as before a release. Each has its own process, so a crash in one doesn't stop the others. The input that crashed stays in `core/.build/fuzz`.

- **It looks for more than crashes.** An editable file must save back byte for byte the same. A save leaves all of the new text or all of the old, and no other files. Replace All must do the same as replacing the matches one by one. Anything that ignores being cancelled for 20 seconds counts as a hang, and so does a pattern that keeps the find bar busy for 10.
- **It learns.** Swift's compiler can report which code ran, and the fuzzer changes the inputs that reached new code. Random bytes alone rarely get past the first check.
- **It doesn't reach** a full disk, access lists, attributes, or a file that changes during a save. Unit tests do.
- **Wrong use of memory stops it too** (AddressSanitizer). The build is optimized, as Skyed is.
- **Why our own:** Xcode's compiler comes without libFuzzer. The one from swift.org has it, but that is a second toolchain to install and keep up to date. Ours is about 350 lines, and more than half of them are the checks and sample inputs, which libFuzzer would need as well.

An hour on the M4 Max, all three at once, on the finished code. No crash, no hang and no failed check:

| | Inputs |
|---|---|
| Loading | 7.8 million |
| Saving | 2.9 million |
| Find | 4.7 million |

It found three bugs, all in find. They are fixed and have tests:

1. **The window froze** when the find bar got one letter with tens of thousands of accents. Combining them took over 20 seconds, on the main thread.
2. **The window froze** again, for thousands of letters with five accents each: 7.5 seconds, now 0.25.
3. **Replace did nothing** for some matches of patterns like `a*\b` or `\Ga |`. macOS's search only finds them if it starts at the beginning of the text. Now Skyed searches from there if it has to. The review of this step found another pattern of this kind, where Replace put in the wrong text.

## Mutation testing: `make mutate`

Breaks the loading and saving code in one place at a time and runs its tests: other operators and numbers, conditions that are always true or false, missing or swapped statements, missing flags, masks and list items, and errors that are ignored. It fails if no test notices, unless [explained-mutations.txt](../../core/Tests/explained-mutations.txt) says why that is fine. An explanation that isn't needed any more fails too.

| | Mutations |
|---|---|
| Caught by a test | 365 |
| Not caught, but explained | 63 |
| Don't compile | 96 |

That took 19 minutes on the M4 Max, with the fuzzer running next to it.

At first, over 100 mutations went unnoticed. Many were real gaps, and there are tests for them now. The worst: if the swap at the end of a save failed, Skyed could have said that the file was saved, and no test would have noticed.

- **Why our own:** a tool like Muter would be a dependency, and it builds and tests the whole package, with all its parsers. This one copies only loading and saving, so a mutation takes seconds, and several run at a time.
- **It changes text, not syntax trees**, so some mutations don't compile. Those don't count.
- **"Caught" has to mean something.** A test that takes too long, or one that depends on timing or on disk images, can also fail because of the Mac. So after those, the tests must pass again without the mutation, or the run stops.
- **Not in `make check`**, because it takes minutes. `make check` does test the script, and that every explanation belongs to a line that still exists. So changing an explained line means running `make mutate` again.
