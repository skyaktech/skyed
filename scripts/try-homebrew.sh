#!/bin/bash
# Installs Skyed with Homebrew on a Mac that has never had it, the way the README says.
# usage: try-homebrew.sh <folder for screenshots> [zip]
# With a zip, it comes from a tap on this Mac instead of the one on GitHub, because nobody can download a draft.
set -eu
. "$(dirname "$0")/clean-mac.sh"
screenshots=$1
zip=${2:-}
mkdir -p "$screenshots"
# In the front window. A new Mac needs a while for everything.
wait_for_text() {
  for _ in {1..30}; do
    if texts Skyed 2>/dev/null | grep "$1"; then return; fi
    sleep 1
  done
  screencapture -x "$screenshots/failed.png"
  fail "the window doesn't show: $1"
}

[ ! -e "$app" ] && ! command -v skyed || fail "this Mac has Skyed already"
echo "ok   - this Mac has never had Skyed"
brew update --quiet
brew --version

if [ -n "$zip" ]; then
  version=$(basename "$zip" .zip)
  version=${version#Skyed-}
  tap=$(mktemp -d)
  mkdir "$tap/Casks"
  ./scripts/make-cask.sh "$version" "$zip" >"$tap/Casks/skyed.rb"
  brew style "$tap/Casks/skyed.rb"
  echo "ok   - Homebrew has no complaints about the cask"
  ./scripts/make-cask.sh "$version" "$zip" "file://$PWD/$zip" >"$tap/Casks/skyed.rb"
  git -C "$tap" init -q -b main
  git -C "$tap" add -A
  git -C "$tap" -c user.name=CI -c user.email=ci@example.com commit -q -m "skyed $version"
  brew tap skyaktech/tap "$tap"
fi
install=$(grep -m 1 '^brew install ' README.md)
echo "$install"
$install
codesign --verify --deep --strict "$app" || fail "macOS would say that the app is damaged"
[ "$(command -v skyed)" = "$(brew --prefix)/bin/skyed" ] || fail "there is no skyed command"
echo "ok   - Homebrew installs the app and the command"

echo 'fn main() { println!("Skyed opened me"); }' >~/hello.rs
skyed ~/hello.rs & # Waits until someone answers the question.
sleep 10
screencapture -x "$screenshots/1-question.png"
answer_question
wait $! || fail "the skyed command doesn't work"
wait_for_text "Skyed opened me"
screencapture -x "$screenshots/2-file.png"
echo "ok   - the command opens a file"

# Homebrew replaces the app for an update in the same way.
osascript -e 'tell application "Skyed" to activate' -e 'delay 2' \
  -e 'tell application "System Events" to keystroke "// Not saved yet. "'
wait_for_text "Not saved yet"
brew reinstall --cask skyaktech/tap/skyed
screencapture -x "$screenshots/3-unsaved.png"
running || fail "Homebrew ends Skyed although it has unsaved text"
wait_for_text "Do you want to save the changes"
osascript -e 'tell application "System Events" to click button "Save" of sheet 1 of window 1 of process "Skyed"'
sleep 5
grep "Not saved yet.*Skyed opened me" ~/hello.rs || fail "the unsaved text is lost"
echo "ok   - unsaved text survives an update"

brew uninstall --cask skyaktech/tap/skyed
[ ! -e "$app" ] && ! command -v skyed || fail "Homebrew leaves Skyed behind"
! running || fail "Skyed is still running"
echo "ok   - Homebrew removes Skyed again"
