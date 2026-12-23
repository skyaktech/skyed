#!/bin/bash
# Fails if a text file has trailing whitespace. Files that Git ignores are skipped.
set -u
cd "$(dirname "$0")/.." || exit 1

git grep --untracked -nIE '[[:space:]]+$'
case $? in
  0) echo "Trailing whitespace found, see above." >&2; exit 1 ;;
  1) exit 0 ;;
  *) echo "git grep failed." >&2; exit 1 ;;
esac
