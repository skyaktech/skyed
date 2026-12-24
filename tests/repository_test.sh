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

# Step 2.3: the decision and the plan name the same winner, and only its prototype is left.
winner() { sed -nE 's/^\*\*Winner: (Swift|Rust)\.\*\*.*/\1/p' "$1"; }
decision_names_a_winner() { [ -n "$(winner docs/decisions/001-stack.md)" ]; }
# Every row of the limits table has a result: a number for Swift and one for Rust.
decision_has_every_result() {
  local row
  for row in 'Start with' 'Open another file' 'Key press' 'Memory, 100 KB' 'Idle CPU' 'App size' \
    'Open a 100 MB' 'Memory, 100 MB' '\*\*Score'; do
    grep -qE "^\| $row[^|]*\|[^|]*\|[^|]*\|[^|]*[0-9][^|]*\|[^|]*[0-9][^|]*\|$" \
      docs/decisions/001-stack.md || return 1
  done
}
plan_names_the_same_winner() {
  decision_names_a_winner && [ "$(winner PLAN.md)" = "$(winner docs/decisions/001-stack.md)" ]
}
loser_is_deleted() {
  local kept lost
  case $(winner docs/decisions/001-stack.md) in
    Swift) kept=swift lost=rust ;;
    Rust) kept=rust lost=swift ;;
    *) return 1 ;;
  esac
  [ -d "prototypes/$kept" ] && [ -z "$(git ls-files "prototypes/$lost")" ] &&
    [ ! -e "docs/decisions/$lost-prototype-dependencies.md" ]
}

apple_silicon() { [ "$(uname -m)" = arm64 ]; }

check "runs on macOS 27 or newer" macos_27_or_newer
check "runs on Apple silicon" apple_silicon
check "license is MIT, held by Skyak Tech" grep -qE '^Copyright \(c\) [0-9]{4} Skyak Tech$' LICENSE
check "README exists" test -s README.md
check "CLAUDE.md exists" test -s CLAUDE.md
check "/step command is defined" grep -qx 'name: step' .claude/skills/step/SKILL.md
check "git ignores .claude/worktrees/" git check-ignore -q .claude/worktrees/example
check "docs/decisions/001-stack.md names a winner" decision_names_a_winner
check "docs/decisions/001-stack.md has every result" decision_has_every_result
check "PLAN.md names the same winner" plan_names_the_same_winner
check "the losing prototype is deleted" loser_is_deleted

exit "$failed"
