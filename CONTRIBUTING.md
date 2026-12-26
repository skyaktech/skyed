# Contributing

Bug reports and small fixes are welcome. [Open an issue](https://github.com/skyaktech/skyed/issues) for a bug, with the file that shows it if you can share it. If Skyed ever lost or changed text that you didn't edit, please report that first of all.

## Before you write code

- **New features have to wait.** Until 1.0 ships, Skyed only gets what is on the version 1 list in [PLAN.md](PLAN.md). Autocomplete, language servers, plugins and anything that uses the network are left out on purpose.
- **For anything bigger than a small fix, open an issue first**, so that you don't do work that can't be merged.

## Build and check

The [README](README.md#build-it) says what you need and how to build the app. Then make a branch and run:

```sh
make check
```

This runs every check: formatting, lint, tests and coverage. The first time, it also makes about 260 MB of sample files in `testdata/`. Its tests open and close small windows in the background.

It must pass on your Mac before you open a pull request. CI then runs the same checks, split over several Macs, and has to pass before merging. If the formatting of Swift code is wrong, this fixes it:

```sh
swift format --in-place --recursive app bench cli core
```

In all other files, it only complains about spaces at the end of a line. Remove those by hand.

Some checks take too long for `make check`, so run them yourself:

| When | Run | Takes |
|---|---|---|
| After a small change to loading, saving or find | `make fuzz` | 10 minutes |
| Before a release | `make fuzz SECONDS=3600` | 1 hour |
| After any change to loading or saving | `make mutate` | about 20 minutes |

`make fuzz` feeds in random input, and `make mutate` breaks the code on purpose to see if a test notices. [005-tougher-tests.md](docs/decisions/005-tougher-tests.md) explains both. To measure speed and memory, see [bench/README.md](bench/README.md).

## Rules

- **Never lose or change someone's text.** A file that wasn't edited saves back byte for byte the same.
- **Every fix gets a test** that fails without it.
- **`core` has no UI code**, so its tests stay fast.
- **Stay within the limits** for speed and memory in [PLAN.md](PLAN.md#speed-and-memory-targets).
- **Don't copy code from Moped, Zed's editor or STTextView.** They are GPL and Skyed is MIT. Studying how they behave is fine.
- **A new dependency needs a good reason.** Pin it to an exact version or commit, write a short note in [docs/decisions](docs/decisions) with its license, size, and cost in start time and memory, and add its license to [THIRD-PARTY-LICENSES.txt](THIRD-PARTY-LICENSES.txt).

## Where things are

| Folder | What is in it |
|---|---|
| `core` | Loading, saving, lines, find and highlighting |
| `app` | Windows, tabs, the text view, the find bar and themes |
| `cli` | The `skyed` command |
| `bench` | Measures the start time and memory of any Mac app |
| `docs/decisions` | Why things are the way they are |

The icon is `app/Skyed.icon`, which opens in Icon Composer. That app comes with Xcode. If you change the icon, export `docs/icon.png` again, at 128 pt and 2x.

## Make a release

For maintainers. The version is three numbers, such as 1.2.3.

1. On an up-to-date `main`, run `make check` and `make fuzz SECONDS=3600`.
2. Run `make release VERSION=1.2.3`. It builds and signs the app, waits until Apple has checked it, and uploads it as a draft to the [Releases](https://github.com/skyaktech/skyed/releases) page.
3. CI opens the draft's download on a Mac that has never had Skyed, and installs it with Homebrew on another. Wait until that [passes](https://github.com/skyaktech/skyed/actions/workflows/try-download.yml).
4. Download the zip from the draft with a browser, try the app and the `skyed` command, and publish the draft. GitHub then makes the tag. If something is wrong, delete the draft and start again.
5. Right after that, run `make tap VERSION=1.2.3`, so that Homebrew installs the new version. CI then runs the README's command on a Mac that has never had Skyed. Check that this [passes](https://github.com/skyaktech/skyed/actions/workflows/try-homebrew.yml) too.

The app gets its version from the command, so there is no file to change.

**Once on every Mac that makes releases:**

1. Install a Developer ID Application certificate with its private key. `security find-identity -v -p codesigning` has to list it.
2. Install [GitHub's command](https://cli.github.com), and run `gh auth login`.
3. Make an app-specific password for the Apple Account at [account.apple.com](https://account.apple.com), and save it in the keychain. This asks for that password:

   ```sh
   xcrun notarytool store-credentials skyed --apple-id <account> --team-id <team ID>
   ```

**Only once**, before the first release, make the repository where Homebrew looks for Skyed:

```sh
gh repo create skyaktech/homebrew-tap --public --add-readme --description "Homebrew tap of Skyak Tech"
```

[007-releases.md](docs/decisions/007-releases.md) and [008-homebrew.md](docs/decisions/008-homebrew.md) explain the choices.

## Pull requests

Keep them small, with one change each. Say what changed and why, and include the output of `make check`. Changes reach `main` only through pull requests. By contributing, you agree that your work is under the [MIT license](LICENSE).
