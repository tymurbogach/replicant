#!/bin/bash
# Verify theme restoration without touching the user's session.
set -uo pipefail
HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$HERE/lib.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP" "$STUB_DIR"' EXIT
mkdir "$TMP/.git"
REPO_DIR="$TMP"
CATEGORY_ORDER=(appearance)
source "$HERE/../bin/lib/restore.sh"
find_category() { echo appearance; }
category_field() { echo Appearance; }
restore_area_extras() { :; }
restore_pending() { :; }
restore_theme_pending() { return 0; }
restore_active_theme() { printf 'applied\n' >> "$TMP/applied"; return "${THEME_FAIL:-0}"; }
briefcache_invalidate() { :; }

check_true "dry-run succeeds" core_restore_command 1 0 0 appearance
check_false "dry-run does not apply a theme" test -e "$TMP/applied"
check_true "unconfirmed restore completes without applying" core_restore_command 0 0 0 appearance
check_false "unconfirmed restore does not apply a theme" test -e "$TMP/applied"
check_true "confirmed restore applies a theme" core_restore_command 0 0 1 appearance
check "theme is applied once" "1" "$(wc -l < "$TMP/applied")"
THEME_FAIL=1
check_false "theme failure reports failure" core_restore_command 0 0 1 appearance
summary
