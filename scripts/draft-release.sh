#!/bin/bash
# Builds and signs a version, such as 1.2.3, and uploads it to GitHub as a draft, which only maintainers see.
# Version 0.0.0 is for trying this out: it can come from any branch. Never publish it.
set -eu
fail() { echo "$1" >&2; exit 1; }
cd "$(dirname "$0")/.."
version=${1:-}
tag=v$version
zip=app/.build/Skyed-$version.zip

[ -z "$(git status --porcelain)" ] || fail "Some changes aren't committed, so the release wouldn't have them."
git fetch -q origin
commit=$(git rev-parse HEAD)
if [ "$version" = 0.0.0 ]; then
  [ -n "$(git branch -r --contains "$commit")" ] || fail "GitHub doesn't have this commit yet, so push it first."
else
  [ "$commit" = "$(git rev-parse origin/main)" ] || fail "Releases come from the newest main. This is another commit."
fi
gh auth status >/dev/null || fail "This needs GitHub's command. Install gh, and run: gh auth login"
if gh release view "$tag" >/dev/null 2>&1 || [ -n "$(git ls-remote origin "refs/tags/$tag")" ]; then
  fail "$tag already exists on GitHub. If it's a draft, delete it first."
fi
xcrun notarytool history --keychain-profile skyed >/dev/null ||
  fail "Apple's check needs a password. CONTRIBUTING.md says how to save it."

SIGN_AS="Developer ID Application" ./scripts/make-download.sh "$version"
[ -z "$(git status --porcelain)" ] && [ "$(git rev-parse HEAD)" = "$commit" ] ||
  fail "Something changed during the build, so the download may not match the commit. Start again."
# GitHub makes the tag when the draft is published.
gh release create "$tag" "$zip" --draft --target "$commit" --title "Skyed $version" \
  --notes-file .github/release-notes.md --generate-notes
gh workflow run try-download.yml --ref main -f "tag=$tag" ||
  fail "The draft is on GitHub, but CI couldn't start to try it."
echo "CI now opens the download on a Mac that has never had Skyed. Publish the draft only after that passes:"
echo "https://github.com/skyaktech/skyed/actions/workflows/try-download.yml"
