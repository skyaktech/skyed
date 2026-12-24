# Dependencies of the Swift prototype

For the prototype from step 2.1 only. Step 3.5 decides what Skyed itself uses.

| Package | Pinned to | License | Source size |
|---|---|---|---|
| [Neon](https://github.com/ChimeHQ/Neon) | commit `484d6fb` | BSD-3-Clause | 90 KB |
| [SwiftTreeSitter](https://github.com/ChimeHQ/SwiftTreeSitter) | commit `30b9822` | BSD-3-Clause | 110 KB |
| [Rearrange](https://github.com/ChimeHQ/Rearrange), used by Neon | 2.1.1 | BSD-3-Clause | 20 KB |
| [tree-sitter](https://github.com/tree-sitter/tree-sitter), used by SwiftTreeSitter | 0.25.10 | MIT | 690 KB |
| [tree-sitter-json](https://github.com/tree-sitter/tree-sitter-json) | 0.24.8 | MIT | 50 KB |
| [tree-sitter-rust](https://github.com/tree-sitter/tree-sitter-rust) | 0.24.2 | MIT | 6.5 MB, generated |

`Package.resolved` holds the full commits, and `build.sh` fails rather than use anything else.

- **Why commits:** Neon's last release is from January 2024 and its author recommends `main`, which in turn needs SwiftTreeSitter's `main`.
- **New owners:** in August 2026 the author handed Neon and Rearrange to other maintainers, and SwiftTreeSitter now belongs to the tree-sitter organization. The old addresses redirect. Neon is pinned to the last code change before the move; only its documentation has changed since. On 24 December 2026, Neon belonged to `slsrepo` and Rearrange to `johnrbent`.
- **Cost:** about 12 ms of start time and 28 MB of memory, comparing the same 100 KB file as `.rs` and as `.txt` (medians of 5 launches). The whole app is 1.9 MB on disk.
