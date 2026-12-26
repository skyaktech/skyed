#!/bin/bash
# Puts a published version, such as 1.2.3, in https://github.com/skyaktech/homebrew-tap, where Homebrew finds it.
set -eu
fail() { echo "$1" >&2; exit 1; }
cd "$(dirname "$0")/.."
version=${1:-}
url=https://github.com/skyaktech/skyed/releases/download/v$version/Skyed-$version.zip

[ "$version" != 0.0.0 ] || fail "Version 0.0.0 is only for trying out releases."
gh auth status >/dev/null || fail "This needs GitHub's command. Install gh, and run: gh auth login"
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
# Without logging in, as Homebrew does. So this fails for a draft.
curl -fsSL -o "$folder/Skyed.zip" "$url" || fail "Nobody can download $url. Is that version published?"
gh repo clone skyaktech/homebrew-tap "$folder/tap" ||
  fail "The tap can't be downloaded. CONTRIBUTING.md says how to make it."

mkdir -p "$folder/tap/Casks"
./scripts/make-cask.sh "$version" "$folder/Skyed.zip" >"$folder/tap/Casks/skyed.rb"
git -C "$folder/tap" add Casks/skyed.rb
if git -C "$folder/tap" diff --cached --quiet; then
  echo "The tap has this version already."
else
  git -C "$folder/tap" commit -q -m "skyed $version"
  git -C "$folder/tap" push -q origin HEAD:main
fi
gh workflow run try-homebrew.yml --ref main --repo skyaktech/skyed -f "version=$version" ||
  fail "The tap has the new version, but CI couldn't start to try it."
echo "CI now installs Skyed with Homebrew on a Mac that has never had it:"
echo "https://github.com/skyaktech/skyed/actions/workflows/try-homebrew.yml"
