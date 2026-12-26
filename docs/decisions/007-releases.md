# 007: Release builds

26 December 2026, step 7.2.

## Signed and checked by Apple

Releases are signed with a Developer ID certificate and checked by Apple ("notarized"). So macOS only asks once whether to open Skyed. Without that, it blocks a download until the user allows it in System Settings, and Homebrew's main list wouldn't accept Skyed.

- **The certificate is Nebojsa Jakovljevic's**, because the Apple account belongs to a person. That name is in every download. Showing Skyak Tech needs an account for an organization.
- **It expires on 25 January 2028.** Older downloads keep working, because their signature says when it was made.
- **`make app` doesn't use it**, so anyone can build Skyed.

CI has five secrets:

| Secret | What it is |
|---|---|
| `DEVELOPER_ID_P12` | The certificate with its private key, exported from Keychain Access, in Base64 |
| `DEVELOPER_ID_P12_PASSWORD` | The password chosen for that export |
| `NOTARY_KEY` | The `.p8` file of a team key for App Store Connect, with the role Developer |
| `NOTARY_KEY_ID`, `NOTARY_ISSUER` | The two IDs that App Store Connect shows for that key |

To renew the certificate, the Account Holder makes a new one at developer.apple.com. Then replace the first two secrets.

Anyone who can push a branch here can use these secrets, so be careful with whom you give that right. Pull requests from forks don't get them.

## How it works

`.github/workflows/release.yml` runs when a tag such as `v1.2.3` is pushed:

1. **Build** the app with the version of the tag, sign it, let Apple check it, and zip it.
2. **Open** it on another Mac. GitHub starts every job on a new one, so that Mac has never had Skyed. `scripts/try-download.sh` marks the zip as downloaded, unpacks it as Finder does, and checks that macOS asks no more than whether to open it, and clicks Open. Then it opens a file with the `skyed` command and reads the text in the window. Screenshots are kept with the run.
3. **Draft** a release with the zip. Only a person can publish it.

Pull requests from this repository that change the workflow or its scripts run the first two steps, although the rest of CI is paused. `make check` can't do this, because your Mac has had Skyed.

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

**Whether macOS lets the `skyed` command run on other Macs.** GitHub's Macs also run it before the app is allowed, so they may be less strict with commands. Apple has checked the command too, but try it by hand before publishing.
