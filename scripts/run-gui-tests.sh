#!/bin/bash
# Run the tests of font-size-beauty on a virtual display (Xvfb).
# Usage: bash scripts/run-gui-tests.sh [RESULT_FILE]
# Needs: emacs (GUI build, e.g. emacs-gtk) and xvfb-run.
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
# The default result goes to a new private directory, so that two runs
# do not share a file and no file of another user is overwritten.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
result="${1:-$work/font-size-beauty-gui-tests.txt}"
rm -f "$result" "$result.progress"
status=0
FONT_SIZE_BEAUTY_RESULT="$result" \
  timeout 300 xvfb-run -a -s "-screen 0 1920x1080x24" \
  emacs -Q -l "$root/scripts/run-gui-tests.el" >/dev/null 2>&1 || status=$?
if [ ! -s "$result" ]; then
  # No result: Emacs crashed, hung (timeout) or failed to start.
  echo "ERROR no result (exit status $status); last progress:" >&2
  tail -n 3 "$result.progress" >&2 2>/dev/null || true
  exit 1
fi
cat "$result"
# Fail when a test failed or the run itself raised an error.
if grep -q -E '^(FAILED|ERROR)' "$result"; then
  exit 1
fi
if ! grep -q '^PASSED' "$result"; then
  echo "ERROR no test passed (check FONT_SIZE_BEAUTY_TESTS)" >&2
  exit 1
fi
skipped="$(grep -c '^SKIPPED' "$result" || true)"
if [ "$skipped" -gt 0 ]; then
  echo "WARNING $skipped tests skipped (missing fonts?)" >&2
fi
