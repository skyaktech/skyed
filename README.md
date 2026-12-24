# Skyed

A small, fast text editor for the Mac: Notepad with syntax highlighting. Open a file, read it, change a few lines, save, close.

**Status:** early groundwork. There is no app to download yet. [PLAN.md](PLAN.md) has the scope, the steps and the progress.

## Requirements

macOS 27 or newer, on Apple silicon.

## Development

```sh
make check
```

This runs everything CI runs. Changes reach `main` only through pull requests with passing CI.

```sh
make testdata
```

This makes the sample files in `testdata/`, about 260 MB. `make check` does it too. It needs Xcode's Python. Git tracks only their checksums, in `testdata/SHA256SUMS`.

## License

[MIT](LICENSE)
