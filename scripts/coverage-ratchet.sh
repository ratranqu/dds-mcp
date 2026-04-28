#!/usr/bin/env bash
# Coverage ratchet: enforces that the LCOV line-coverage percentage of the
# current build is not lower than the value committed to coverage-floor.txt.
#
# When coverage IMPROVES on a push to main, the workflow that wraps this
# script auto-updates coverage-floor.txt — see .github/workflows/ci.yml.

set -euo pipefail

FLOOR_FILE="${1:-coverage-floor.txt}"
LCOV_FILE="${2:-coverage.lcov}"

if [[ ! -f "$LCOV_FILE" ]]; then
    echo "coverage-ratchet: lcov file '$LCOV_FILE' not found" >&2
    exit 1
fi
if [[ ! -f "$FLOOR_FILE" ]]; then
    echo "0" > "$FLOOR_FILE"
fi

LH=$(awk -F: '/^LH:/ { sum += $2 } END { print sum + 0 }' "$LCOV_FILE")
LF=$(awk -F: '/^LF:/ { sum += $2 } END { print sum + 0 }' "$LCOV_FILE")
if [[ "$LF" -eq 0 ]]; then
    echo "coverage-ratchet: no lines found in lcov" >&2
    exit 1
fi
PERCENT=$(awk -v lh="$LH" -v lf="$LF" 'BEGIN { printf "%.2f", (lh / lf) * 100 }')
FLOOR=$(tr -d ' \n' < "$FLOOR_FILE")
echo "coverage: ${PERCENT}% (floor ${FLOOR}%)"

awk -v p="$PERCENT" -v f="$FLOOR" 'BEGIN {
    if (p + 0 < f + 0 - 0.01) {
        print "ERROR: coverage " p "% is below floor " f "%"
        exit 1
    }
}'

echo "$PERCENT"
