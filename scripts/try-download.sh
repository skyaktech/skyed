#!/bin/bash
# Opens a downloaded Skyed on a Mac that has never had it, the way the README says.
# usage: try-download.sh <zip> <folder for screenshots>
# Only for the release workflow: it installs Skyed, and expects a Mac that is thrown away afterwards.
set -eu
fail() { echo "FAIL - $1" >&2; exit 1; }
[ "${GITHUB_ACTIONS:-}" = true ] || fail "this only runs on GitHub Actions"
here=$(cd "$(dirname "$0")" && pwd)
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
mv ~/Downloads/Skyed.app "$app"
xattr -p com.apple.quarantine "$app" || fail "the app isn't marked as downloaded"
codesign --verify --deep --strict "$app" || fail "macOS would say that the app is damaged"
echo "ok   - unpacks to an app that isn't damaged"

spctl --status | grep -q "assessments enabled" || fail "this Mac doesn't check downloads"
open "$app" & # Waits until someone answers the warning.
sleep 10
screencapture -x "$screenshots/1-blocked.png"
! running || fail "macOS didn't block it, so this Mac isn't like a new one"
texts CoreServicesUIAgent | grep "Not Opened" || fail "there is no warning"
osascript -e 'tell application "System Events" to click button "Done" of window 1 of process "CoreServicesUIAgent"'
wait $! || true
echo "ok   - macOS blocks it at first, with the warning that the README describes"

# Open Anyway in System Settings needs a password, so it can't be clicked here. This is what it leaves
# behind: a mark that says "approved" on the app and its program. All other files keep the old one.
for file in "$app" "$app/Contents/MacOS/Skyed"; do
  mark=$(xattr -p com.apple.quarantine "$file")
  xattr -w com.apple.quarantine "01c1;${mark#*;}" "$file"
done

echo 'fn main() { println!("Skyed opened me"); }' >~/hello.rs
"$app/Contents/Helpers/skyed" ~/hello.rs
sleep 10
screencapture -x "$screenshots/2-opened.png"
running || fail "Skyed isn't running"
texts Skyed | grep "Skyed opened me" || fail "the text isn't in the window"
echo "ok   - Skyed opens and shows the text of a file"
