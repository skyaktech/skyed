#!/bin/bash
# Opens a downloaded Skyed on a Mac that has never had it, the way the README says.
# usage: try-download.sh <zip> <folder for screenshots>
# Only for CI: it installs Skyed, and expects a Mac that is thrown away afterwards.
set -eu
fail() { echo "FAIL - $1" >&2; exit 1; }
[ "${GITHUB_ACTIONS:-}" = true ] || fail "this only runs on GitHub Actions"
screenshots=$2
mkdir -p "$screenshots"
app=/Applications/Skyed.app

# Everything that can be read in the front window of a process.
texts() {
  osascript - "$1" <<'END'
on run arguments
  set found to ""
  tell application "System Events" to tell window 1 of process (item 1 of arguments)
    repeat with element in (entire contents as list)
      try
        if value of element is not missing value then set found to found & value of element & linefeed
      end try
    end repeat
  end tell
  return found
end run
END
}
running() { pgrep -f "$app/Contents/MacOS/Skyed" >/dev/null; }

[ ! -e "$app" ] || fail "this Mac has Skyed already"
echo "ok   - this Mac has never had Skyed"

# Browsers mark every download, and macOS checks apps with that mark. Archive Utility, which unpacks a
# zip that is double-clicked, passes the mark on.
zip=~/Downloads/$(basename "$1")
mkdir -p ~/Downloads
cp "$1" "$zip"
xattr -w com.apple.quarantine "0083;$(printf %x "$(date +%s)");Safari;$(uuidgen)" "$zip"
open -a "Archive Utility" "$zip"
for _ in {1..60}; do [ -e ~/Downloads/Skyed.app ] && break; sleep 0.5; done
sleep 2
# With Finder, because macOS runs a new app from a hidden folder unless a person has moved it.
osascript -e 'tell application "Finder" to move (POSIX file "'"$HOME"'/Downloads/Skyed.app" as alias) to (POSIX file "/Applications" as alias)' >/dev/null
xattr -p com.apple.quarantine "$app" || fail "the app isn't marked as downloaded"
codesign --verify --deep --strict "$app" || fail "macOS would say that the app is damaged"
echo "ok   - unpacks to an app that isn't damaged"

spctl --status | grep -q "assessments enabled" || fail "this Mac doesn't check downloads"
spctl --assess --type execute -vv "$app" 2>&1 | tee /dev/stderr | grep -q "source=Notarized Developer ID" ||
  fail "Apple hasn't checked this app"
xcrun stapler validate "$app" || fail "the app only opens with a network"
echo "ok   - Apple has checked the app"

open "$app" & # Waits until someone answers the question.
sleep 10
screencapture -x "$screenshots/1-question.png"
texts CoreServicesUIAgent | grep "downloaded from the Internet" || fail "macOS doesn't ask the usual question"
osascript -e 'tell application "System Events" to click button "Open" of window 1 of process "CoreServicesUIAgent"'
wait $!
sleep 5
if ! running; then
  screencapture -x "$screenshots/2-not-running.png"
  pgrep -fl Skyed || true
  cat ~/Library/Logs/DiagnosticReports/Skyed* 2>/dev/null | head -60 || true
  fail "Skyed doesn't open"
fi
echo "ok   - macOS only asks once whether to open it"
pkill -f "$app/Contents/MacOS/Skyed"
sleep 2

echo 'fn main() { println!("Skyed opened me"); }' >~/hello.rs
"$app/Contents/Helpers/skyed" ~/hello.rs
sleep 10
screencapture -x "$screenshots/2-file.png"
running || fail "Skyed isn't running"
texts Skyed | grep "Skyed opened me" || fail "the text isn't in the window"
echo "ok   - Skyed opens and shows the text of a file"
