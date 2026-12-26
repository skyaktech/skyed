# Skyed

A small, fast text editor for the Mac: Notepad with syntax highlighting. Open a file, read it, change a few lines, save, close.

**Status:** early. You can build an app that opens, edits and saves text files with syntax highlighting, line numbers, find and replace, tabs, and light and dark themes that follow macOS. [PLAN.md](PLAN.md) has the scope, the steps and the progress.

## Requirements

macOS 27 or newer, on Apple silicon.

## Development

```sh
make app
ln -s "$PWD/app/.build/Skyed.app/Contents/Helpers/skyed" /opt/homebrew/bin/
```

This builds the app and adds the `skyed` command. Any folder in your `PATH` works. The link has to point into the app, so don't copy the command.

```sh
skyed notes.txt         # Saving creates the file if it doesn't exist yet.
skyed src/main.rs:42    # Goes to line 42.
```

```sh
make check
```

This runs every check. Changes reach `main` only through pull requests, and it must pass before you open one. CI runs the same command, but only when started by hand for now.

```sh
make fuzz      # An hour of random input for loading, saving and find.
make mutate    # Breaks the loading and saving code in hundreds of ways, to see if a test notices.
```

`make check` only fuzzes for a few seconds, so run these yourself:

- **After a small change to loading, saving or find:** `make fuzz SECONDS=600`, which takes 10 minutes.
- **Before a release:** `make fuzz`, the full hour. Some bugs take longer than 10 minutes to show up.
- **After any change to loading or saving:** `make mutate`, about 20 minutes.

[005-tougher-tests.md](docs/decisions/005-tougher-tests.md) explains both.

```sh
make testdata
```

This makes the sample files in `testdata/`, about 260 MB. `make check` does it too. It needs Xcode's Python. Git tracks only their checksums, in `testdata/SHA256SUMS`.

## License

[MIT](LICENSE)
