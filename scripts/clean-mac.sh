# What try-download.sh and try-homebrew.sh share. Only for CI: they install Skyed, and expect a Mac that is
# thrown away afterwards.
fail() { echo "FAIL - $1" >&2; exit 1; }
[ "${GITHUB_ACTIONS:-}" = true ] || fail "this only runs on GitHub Actions"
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
# In any folder, because macOS runs a new app from a hidden one unless a person has dragged it somewhere.
program=/Skyed.app/Contents/MacOS/Skyed
running() { pgrep -f "$program" >/dev/null; }

# macOS asks once whether to open an app from the Internet.
answer_question() {
  texts CoreServicesUIAgent | grep "downloaded from the Internet" || fail "macOS doesn't ask the usual question"
  osascript -e 'tell application "System Events" to click button "Open" of window 1 of process "CoreServicesUIAgent"'
}
