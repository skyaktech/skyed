# 009: TOML and YAML highlighting

30 December 2026, step 8.1.

Use the two Tree-sitter grammars with Skyed's own queries and the same 1 MB limit as
[the other languages](002-highlighting.md). Both are MIT licensed. The versions are
exact in `core/Package.swift`, with commits in both `Package.resolved` files.

| Parser | Version | Parser and scanner source | Memory for a 1 MB sample |
|---|---|---:|---:|
| [tree-sitter-toml](https://github.com/tree-sitter-grammars/tree-sitter-toml) | 0.7.0 | 137 KB | 42 MB |
| [tree-sitter-yaml](https://github.com/tree-sitter-grammars/tree-sitter-yaml) | 0.8.0 | 563 KB | 61 MB |

Memory above is the extra allocation in `testMemoryFor1MB`, after asking for colors
for the first 5,000 characters. Both parsers release their trees above 1,000,000 UTF-8 bytes.

## On screen

Release build, M4 Max, macOS 27.0.1. The app bundle is 6.5 MB. Medians of three
launches per language after a warm-up. With 100 KB, open the other language's
100 KB sample second. Measure typing separately with 100 keys per launch near 1 MB.

| Sample | First text | Second file | App memory | Idle CPU | Key press | 95th percentile |
|---|---:|---:|---:|---:|---:|---:|
| TOML | 335 ms | 164 ms | 38 MB | 0.06% | 21.7 ms | 25.3 ms |
| YAML | 328 ms | 157 ms | 40 MB | 0.09% | 23.0 ms | 31.7 ms |

In one separate launch each without typing, the 1 MB samples used 75 MB and 93 MB
for the whole app, with 0.05% idle CPU. The 100 MB JSON control took 700 ms and
259 MB (median of three launches). One of the three 100 KB YAML launches reached
2.22% idle CPU; the other two were 0.08% and 0.09%. The limit applies to the median.
