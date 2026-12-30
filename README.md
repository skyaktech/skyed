<img src="docs/icon.png" width="128" height="128" alt="">

# Skyed

A small, fast text editor for the Mac: Notepad with syntax highlighting. Open a file, read it, change a few lines, save, close.

- **Highlights** JSON, JavaScript, TypeScript, Rust, Markdown, HTML, TOML, YAML (`.yaml` and `.yml`), Shell (`.sh`, `.bash`, `.zsh`), Python (`.py`, `.pyi`, `.pyw`), CSS and Swift in files up to 1 MB
- **Opens files up to 100 MB**, also with very long lines
- **Finds and replaces**, including with regular expressions
- **Opens files from the terminal**, also at a line: `skyed file.rs:42`
- **Has** tabs, line numbers, and light and dark themes that follow macOS
- **Is careful with your text:** a file you didn't edit saves back byte for byte the same
- **Never uses the network**

There is no autocomplete, AI, Git, project folders or plugins, and that is on purpose. [PLAN.md](PLAN.md) has the full scope.

**Status:** version 1.0 is out. Build from source for TOML, YAML, Shell, Python, CSS and Swift. Shell uses the Bash grammar, so some zsh syntax may appear plain or have the wrong color.

## How fast it is

Measured on 26 December 2026 with an M4 Max, a 120 Hz screen and macOS 27.0.1:

| What | Skyed | Limit |
|---|---|---|
| Start with a 100 KB file, until its text is visible | 305 ms | 400 ms |
| Open another file while Skyed is running | 188 ms | 200 ms |
| Key press until it shows on screen, any file size | 26 ms | 33 ms |
| Memory with one 100 KB file open | 38 MB | 120 MB |
| CPU when idle | 0.11% | 0.5% |
| App size on disk | 6.1 MB | 30 MB |
| Open a 100 MB file, until the first screen is visible | 690 ms | 2 s |
| Memory with a 100 MB file open | 251 MB | 500 MB |

The limits are Skyed's own, and it meets all of them. Skyed's tests had left thousands of deleted copies in this Mac's list of apps, which made it start 0.2 seconds later. So it was measured under another name, as [bench](bench/README.md#if-skyed-starts-slowly-on-your-mac) explains.

These are medians of 20 launches with 100 KB, 4 with 100 MB, and 3 with 100 key presses each. The files were Rust and JSON, and the slower one counts. Key presses were measured with 100 KB, 1 MB and 100 MB. [bench](bench/README.md) is the tool, and it measures any Mac app.

## Download it

You need a Mac with Apple silicon and macOS 27 or newer.

**With [Homebrew](https://brew.sh)**, this installs the app and the `skyed` command:

```sh
brew install skyaktech/tap/skyed
```

macOS asks once whether you are sure, so click Open. If you installed Skyed in another way before, first move it from Applications to the Trash. `brew upgrade` gets new versions. It restarts Skyed, which first asks about unsaved changes, so save your work before.

**Without Homebrew:**

1. Download the `Skyed-` zip of the newest version from [Releases](https://github.com/skyaktech/skyed/releases). Open it, and move Skyed to Applications.
2. Open Skyed. macOS asks once whether you are sure, so click Open. Apple has checked every release for malware.

3. For the `skyed` command, run this in Terminal. `sudo` asks for your password.

   ```sh
   sudo mkdir -p /usr/local/bin
   sudo ln -sf /Applications/Skyed.app/Contents/Helpers/skyed /usr/local/bin/skyed
   ```

## Build it

You need:

- A Mac with Apple silicon and macOS 27 or newer
- [Xcode 27](https://apps.apple.com/app/xcode/id497799835) or newer, from the App Store. The Command Line Tools alone aren't enough.

Open Xcode once and accept its license. If you had the Command Line Tools before Xcode, also run `sudo xcode-select -s /Applications/Xcode.app`.

Then, in Terminal:

```sh
git clone https://github.com/skyaktech/skyed.git
cd skyed
make app
```

This downloads the parsers for highlighting, about 500 MB, and builds `app/.build/Skyed.app`.

To install the app and the `skyed` command, stay in the same folder. `sudo` asks for your password.

```sh
cp -R app/.build/Skyed.app /Applications/
sudo mkdir -p /usr/local/bin
sudo ln -sf /Applications/Skyed.app/Contents/Helpers/skyed /usr/local/bin/skyed
```

The command has to be a link into the app, so don't copy it.

To update later, quit Skyed and move it from Applications to the Trash. Then run `git pull`, `make app` and the `cp` line again.

## Use it

Open Skyed from Applications, or a file from the terminal:

```sh
skyed notes.txt         # Saving creates the file if it doesn't exist yet.
skyed src/main.rs:42    # Goes to line 42.
```

Skyed quits when you close its last window. The menus show what it can do, and the keys for it.

## Contributing

[CONTRIBUTING.md](CONTRIBUTING.md) explains how to report a bug, run the checks and open a pull request.

## License

[MIT](LICENSE). Skyed includes tree-sitter and its parsers, see [THIRD-PARTY-LICENSES.txt](THIRD-PARTY-LICENSES.txt).
