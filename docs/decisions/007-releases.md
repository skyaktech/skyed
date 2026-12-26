# 007: Release builds

26 December 2026, step 7.2.

## Signed and checked by Apple

Releases are signed with a Developer ID certificate and checked by Apple ("notarized"). So macOS only asks once whether to open Skyed. Without that, it blocks a download until the user allows it in System Settings, and Homebrew's main list wouldn't accept Skyed.

- **The certificate has the maintainer's own name**, because the Apple account belongs to a person. It is in every download. Showing Skyak Tech needs an account for an organization.
- **It expires on 25 January 2028.** Older downloads keep working, because their signature says when it was made.
- **`make app` and `make download` don't use it**, so anyone can build Skyed.

## Built on the maintainer's Mac, not by CI

The private key and the password for Apple never leave that Mac. If CI signed the app, GitHub would have both, and anything that runs in that workflow could sign malware with the maintainer's name. Revoking the certificate would then also block every download signed with it. Releases are rare, so one more command is a small price.

The cost is that a release depends on the setup of one Mac. So CI tries every download on a clean one.

## How it works

`make release VERSION=1.2.3` runs `scripts/draft-release.sh`:

1. It stops unless everything is committed and this is the newest `main`.
2. It builds the app with that version, signs it, lets Apple check it, and zips it.
3. It uploads the zip as a draft. GitHub makes the tag when a person publishes the draft.
4. It starts `.github/workflows/try-download.yml`. GitHub gives every job a new Mac, so that one has never had Skyed. `scripts/try-download.sh` marks the zip as downloaded, unpacks it as Finder does, checks that macOS asks no more than whether to open it, and clicks Open. Then it opens a file with the `skyed` command and reads the text in the window. Screenshots are kept with the run. The zip is too, for one day, and everyone can download it there.

Version 0.0.0 is for trying this out from a branch. Never publish it.

**A zip and not a disk image:** Homebrew takes both, and a zip needs no extra tools.

## New dependencies

Only CI uses them, so they cost Skyed nothing. Both are from GitHub, have the MIT license, and are pinned to a commit.

| Action | Version | For |
|---|---|---|
| `actions/upload-artifact` | 7.0.2 | Passing the zip to the clean Mac, and keeping the screenshots |
| `actions/download-artifact` | 8.0.2 | Getting the zip there |

## What the test can't check

**Whether macOS lets the `skyed` command run on other Macs.** GitHub's Macs also run it before the app is allowed, so they may be less strict with commands. Apple has checked the command too, but try it by hand before publishing.
