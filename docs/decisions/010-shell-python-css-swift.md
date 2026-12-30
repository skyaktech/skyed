# 010: Shell, Python, CSS and Swift highlighting

30 December 2026, step 8.2.

Use four MIT Tree-sitter grammars with Skyed's own queries and the existing
[1 MB limit](002-highlighting.md). `core/Package.swift` pins each version and
both `Package.resolved` files record the commits.

| Parser | Version | Parser and scanner source | Memory for a 1 MB sample |
|---|---|---:|---:|
| [tree-sitter-bash](https://github.com/tree-sitter/tree-sitter-bash) | 0.25.1 | 10.0 MB | 31 MB |
| [tree-sitter-python](https://github.com/tree-sitter/tree-sitter-python) | 0.23.6 | 3.4 MB | 40 MB |
| [tree-sitter-css](https://github.com/tree-sitter/tree-sitter-css) | 0.23.2 | 452 KB | 21 MB |
| [tree-sitter-swift](https://github.com/alex-pinkus/tree-sitter-swift) | 0.7.6-with-generated-files | 106.7 MB | 48 MB |

The Bash grammar covers common syntax across `.sh`, `.bash` and `.zsh`. It can
misread zsh extensions. CSS also applies inside HTML `<style>` elements.
Python and CSS use releases that explicitly include `scanner.c` in SwiftPM.
Swift's generated files let us build with Xcode alone.

`testMemoryFor1MB` measures extra allocations for the first 5,000 characters in
view. Each parser releases its tree above 1,000,000 UTF-8 bytes. The release
app grew from [6.5 MB](009-toml-yaml.md) to 16.4 MB, below the 20 MB target.

## On screen

Release build on an M4 Max running macOS 27.0.1. Medians of three launches
after a warm-up. Open the next row's 100 KB file second, wrapping back to
Shell after Swift. Measure typing separately near 1 MB, 100 keys per launch.

| Sample | First text | Second file | App memory | Idle CPU | Key press | 95th percentile |
|---|---:|---:|---:|---:|---:|---:|
| Shell | 358 ms | 153 ms | 37 MB | 0.07% | 21.9 ms | 25.8 ms |
| Python | 377 ms | 151 ms | 38 MB | 0.05% | 22.6 ms | 26.0 ms |
| CSS | 366 ms | 160 ms | 36 MB | 0.06% | 19.9 ms | 26.2 ms |
| Swift | 375 ms | 154 ms | 39 MB | 0.05% | 22.8 ms | 26.8 ms |

The 100 MB JSON control took 734 ms and 259 MB.
