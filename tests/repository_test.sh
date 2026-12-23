#!/bin/bash
# Placeholder until there is code to test: checks the platform and the setup from step 1.1.
set -u
cd "$(dirname "$0")/.." || exit 1

failed=0
check() {
  local name=$1
  shift
  if "$@" >/dev/null 2>&1; then
    echo "ok   - $name"
  else
    echo "FAIL - $name"
    failed=1
  fi
}

macos_27_or_newer() { [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 27 ]; }
apple_silicon() { [ "$(uname -m)" = arm64 ]; }

check "runs on macOS 27 or newer" macos_27_or_newer
check "runs on Apple silicon" apple_silicon
check "license is MIT, held by Skyak Tech" grep -qE '^Copyright \(c\) [0-9]{4} Skyak Tech$' LICENSE
check "README exists" test -s README.md
check "CLAUDE.md exists" test -s CLAUDE.md
check "/step command is defined" grep -qx 'name: step' .claude/skills/step/SKILL.md
check "git ignores .claude/worktrees/" git check-ignore -q .claude/worktrees/example

exit "$failed"
