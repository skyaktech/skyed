# 007: Release builds

26 December 2026, step 7.2.

## Not signed with an Apple account

A paid Apple Developer account costs about $99 a year. There is none yet, so macOS blocks a downloaded Skyed until the user clicks Open Anyway in System Settings. The README and every release say how.

The app still has a signature, but one without a name ("ad hoc"). Without a valid one, macOS says that the app is damaged, and there is no way to open it anyway.

With an account, two things change: `app/build.sh` signs with it, and `scripts/make-release.sh` sends the app to Apple to be checked ("notarized") before it makes the zip. Then the steps about System Settings can go.

## How it works

`.github/workflows/release.yml` runs when a tag such as `v1.2.3` is pushed:

1. **Build** the app with the version of the tag, and zip it.
2. **Open** it on another Mac. GitHub starts every job on a new one, so that Mac has never had Skyed. `scripts/try-download.sh` marks the zip as downloaded, unpacks it as Finder does, and checks that macOS shows the warning. Then it opens a file with the `skyed` command and reads the text in the window. Screenshots are kept with the run.
3. **Draft** a release with the zip. Only a person can publish it.

Pull requests that change the workflow or its scripts run the first two steps, although the rest of CI is paused. `make check` can't do this, because your Mac has had Skyed.

- **A zip and not a disk image:** Homebrew takes both, and a zip needs no extra tools.
- **The tag is the only place with the version.** Nothing can disagree with it, and a release needs no pull request.
- **CI doesn't run `make check` for a release.** That is step 1 in CONTRIBUTING.md, on your Mac.

## New dependencies

Only CI uses them, so they cost Skyed nothing. Both are from GitHub, have the MIT license, and are pinned to a commit.

| Action | Version | For |
|---|---|---|
| `actions/upload-artifact` | 7.0.2 | Passing the zip to the next job, and keeping the screenshots |
| `actions/download-artifact` | 8.0.2 | Getting the zip in the next job |

## What the test can't check

- **Clicking Open Anyway.** It needs a password. The test sets the mark that approved apps have instead.
- **Whether macOS blocks the `skyed` command.** The command keeps the mark of a download, because only the app gets approved. On GitHub's Macs it runs, but there it also runs before the app is approved. They may be less strict with commands than other Macs, so try the command by hand before publishing.
