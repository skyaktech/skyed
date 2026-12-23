# Dependencies of the Rust prototype

For step 2.2 only. If step 2.3 picks Swift, delete this note together with the prototype.

| Crate | Pinned to | License |
|---|---|---|
| [gpui-kit](https://github.com/longbridge/gpui-kit), with the Rust and JSON grammars | 1.1.0 | Apache-2.0 |
| [futures](https://github.com/rust-lang/futures-rs), to hand opened files to the app | 0.3.34 | MIT or Apache-2.0 |
| [libc](https://github.com/rust-lang/libc), for the clock that bench uses | 0.2.192 | MIT or Apache-2.0 |
| [url](https://github.com/servo/rust-url), because macOS sends files as URLs | 2.5.9 | MIT or Apache-2.0 |

`gpui-kit` brings the rest, including GPUI 0.3.0 and tree-sitter 0.27.3: about 370 crates in the Mac app. `Cargo.lock` pins all of them, and the build uses `--locked`. The last three were already among them.

- **Licenses:** every crate's stated license is permissive, except `option-ext` and the build tool `cbindgen`, which are MPL-2.0. That is fine in an MIT app as long as those crates stay unmodified or their changes are published. None is GPL.
- **Young:** GPUI Kit 1.0.0 is from 14 December 2026 and 1.1.0 from 21 December. GPUI itself is still 0.3.
- **Shaders:** GPUI Kit always compiles GPUI's shaders when the app starts, not when it is built. The very first launch took 650 ms, later ones about 280 ms.
- **Cost:** a window with one word in it, and no editor, already takes about 250 ms to appear, 37 MB of memory once idle, and 11 MB on disk.
