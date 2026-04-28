#!/usr/bin/env bash
# Updates coverage-floor.txt to the current measured percentage *only when
# the new value is higher* than what's stored. Intended to be run on the
# main branch after a successful merge — never on PR builds.

set -euo pipefail

NEW_PERCENT="$1"
FLOOR_FILE="${2:-coverage-floor.txt}"

if [[ ! -f "$FLOOR_FILE" ]]; then
    echo "0" > "$FLOOR_FILE"
fi
CUR=$(tr -d ' \n' < "$FLOOR_FILE")

awk -v new="$NEW_PERCENT" -v cur="$CUR" 'BEGIN {
    if (new + 0 > cur + 0) { print new; exit 0 }
    print cur
}' > "$FLOOR_FILE.new"

mv "$FLOOR_FILE.new" "$FLOOR_FILE"
cat "$FLOOR_FILE"
