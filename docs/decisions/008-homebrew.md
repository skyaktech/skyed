# 008: Homebrew

26 December 2026, step 7.3.

## Our own tap

`brew install skyaktech/tap/skyed` installs the app and the `skyed` command. A tap is a repository that Homebrew reads. Ours is [skyaktech/homebrew-tap](https://github.com/skyaktech/homebrew-tap), and it only has one file for Skyed, `Casks/skyed.rb`.

- **Not in this repository:** Homebrew only finds a tap by its short name if the repository's name starts with `homebrew-`. Otherwise everyone needs a second command with the full address, and gets all of Skyed's source with it.
- **Not Homebrew's main list yet:** that needs more stars than a new project has, see "Still to decide" in [PLAN.md](../../PLAN.md).
- **It installs the same zip as the Releases page**, and nothing is built on the user's Mac. The file has the zip's checksum, so Homebrew refuses any other.
- **macOS still asks once** whether to open Skyed, because Homebrew marks the app as downloaded.

## How it works

`make tap VERSION=1.2.3` runs `scripts/update-tap.sh` after a person has published that version:

1. It downloads the zip without logging in, as Homebrew does. That fails for a draft, so the tap never has a version that nobody can get.
2. `scripts/make-cask.sh` writes the file, which goes to the tap.
3. It starts `.github/workflows/try-homebrew.yml`, which runs the README's command on a Mac that has never had Skyed.

It is a command for the maintainer and not a part of CI, because CI would need a password for the other repository.

**Before publishing**, `make release` has CI install the draft's zip with Homebrew too. Nobody can download a draft, so that uses a tap on the same Mac. Only the addresses of the tap and the zip are different.

## Updates and unsaved text

Before Homebrew replaces or removes Skyed, it asks Skyed to quit. If something isn't saved, Skyed asks about it as always. Homebrew waits 10 seconds, warns that Skyed did not quit, and replaces the app. The old Skyed keeps running with its question, and Save still works. If nothing is unsaved, Skyed quits, and Homebrew opens the new one, without the files that were open. CI checks both with `brew upgrade`. The file for Homebrew never tells it to force Skyed to quit.

macOS may ask first whether the terminal may control Skyed. If the answer is no, Skyed never hears that it should quit, so it asks nothing. Homebrew replaces the app anyway, and the old Skyed keeps running with its text.

## What the tests can't check

Until a version is published, these have only run with stand-ins:

- Homebrew getting the tap and the zip from GitHub
- `make tap` with the real tap
- `try-homebrew.yml`, which GitHub only starts once it is on `main`

`make tap` does all of it for the first release, so 1.0 isn't finished until `try-homebrew.yml` passes.

## Cost

Nothing for Skyed: the app doesn't know about Homebrew. There are no new dependencies.
