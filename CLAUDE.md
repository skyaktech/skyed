# Skyed

A small, fast text editor for macOS 27+ on Apple silicon. [PLAN.md](PLAN.md) is the source of truth for scope, steps and rules: read it before changing anything.

- **Bundle ID:** `tech.skyak.skyed`
- **Check everything:** `make check`, the same command CI runs. It must pass before you open a pull request.
- **Work in steps:** one step from PLAN.md per branch and pull request. Never push to `main`, and never merge.
- **Stay in scope:** if a feature isn't on PLAN.md's version 1 list, don't build it.
- **Never lose or change someone's text.** A file that wasn't edited saves back byte for byte the same.
- **Keep `core` free of UI code.**
- **Dependencies:** pin to an exact version or commit, and add a note in `docs/decisions/`.
- **Never copy code from Moped, Zed's editor or STTextView.** They are GPL and Skyed is MIT.
- **Swift or Rust isn't decided yet.** Step 2.3 decides. Until then, don't add code outside `prototypes/` that assumes either one, unless the step needs it.
