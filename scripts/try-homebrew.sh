#!/bin/bash
# Installs Skyed with Homebrew on a Mac that has never had it, the way the README says.
# usage: try-homebrew.sh <folder for screenshots> <published version, or zip of a draft>
# A zip comes from a tap on this Mac instead of the one on GitHub, because nobody can download a draft.
set -eu
. "$(dirname "$0")/clean-mac.sh"
screenshots=$1
version=${2:-}
zip=
if [ -f "$version" ]; then
  zip=$version
  version=$(basename "$zip" .zip)
  version=${version#Skyed-}
fi
[ -n "$version" ] || fail "it needs a version or a zip"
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
# Has the tap on this Mac say that the zip is this version.
offer() {
  ./scripts/make-cask.sh "$1" "$zip" "file://$PWD/$zip" >"$tap/Casks/skyed.rb"
  git -C "$tap" add -A
  git -C "$tap" -c user.name=CI -c user.email=ci@example.com commit -q -m "skyed $1"
}
# Installs a newer version. The tap on GitHub has none, so there it installs the same one again.
update() {
  if [ -n "$zip" ]; then
    offer "$1"
    brew update --quiet
    brew upgrade skyaktech/tap/skyed
    brew list --cask --versions skyed | grep -Fx "skyed $1" || fail "Homebrew doesn't update Skyed"
  else
    brew reinstall --cask skyaktech/tap/skyed
  fi
}

[ ! -e "$app" ] && ! command -v skyed || fail "this Mac has Skyed already"
echo "ok   - this Mac has never had Skyed"
brew update --quiet
brew --version

if [ -n "$zip" ]; then
  tap=$(mktemp -d)
  mkdir "$tap/Casks"
  ./scripts/make-cask.sh "$version" "$zip" >"$tap/Casks/skyed.rb"
  brew style "$tap/Casks/skyed.rb"
  echo "ok   - Homebrew has no complaints about the cask"
  git -C "$tap" init -q -b main
  offer "$version"
  brew tap skyaktech/tap "$tap"
fi
install=$(grep -m 1 '^brew install ' README.md)
echo "$install"
$install
codesign --verify --deep --strict "$app" || fail "macOS would say that the app is damaged"
installed=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
[ "$installed" = "$version" ] || fail "this is version $installed and not $version"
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

osascript -e 'tell application "Skyed" to activate' -e 'delay 2' \
  -e 'tell application "System Events" to keystroke "// Not saved yet. "'
wait_for_text "Not saved yet"
update 1000.0.0
screencapture -x "$screenshots/3-unsaved.png"
running || fail "Homebrew ends Skyed although it has unsaved text"
wait_for_text "Do you want to save the changes"
osascript -e 'tell application "System Events" to click button "Save" of sheet 1 of window 1 of process "Skyed"'
sleep 5
grep "Not saved yet.*Skyed opened me" ~/hello.rs || fail "the unsaved text is lost"
echo "ok   - unsaved text survives an update"

if [ -n "$zip" ]; then
  ! running || fail "Skyed doesn't quit after saving"
  skyed ~/hello.rs
  wait_for_text "Skyed opened me"
  old=$(pgrep -f "$program")
  update 1000.0.1
  sleep 5
  screencapture -x "$screenshots/4-updated.png"
  running || fail "Homebrew doesn't open Skyed again"
  [ "$(pgrep -f "$program")" != "$old" ] || fail "the old Skyed is still running"
  echo "ok   - with nothing unsaved, an update restarts Skyed"
fi

brew uninstall --cask skyaktech/tap/skyed
[ ! -e "$app" ] && ! command -v skyed || fail "Homebrew leaves Skyed behind"
! running || fail "Skyed is still running"
echo "ok   - Homebrew removes Skyed again"
