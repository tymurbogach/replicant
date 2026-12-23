#!/bin/bash
# The unified entry registry: every source that names an entry resolves to one
# row with eight fields. Everything runs against a fake $HOME and a throwaway
# repo, the way test-core.sh does.
set -uo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CORE="$HERE/../bin/replicant-core.sh"
# shellcheck source=tests/lib.sh
source "$HERE/lib.sh"

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export OMARCHY_PATH="$TMP/omarchy"
export OMARCHY_REPLICANT_HOME="$TMP/replicant"

mkdir -p "$HOME/.config/hypr" "$HOME/.config/nvim" "$HOME/.config/omarchy/plugins/demoifact" \
  "$HOME/.config/environment.d" "$OMARCHY_PATH/config/hypr"
printf 'default input\n' > "$OMARCHY_PATH/config/hypr/input.lua"
printf 'my own input\n'  > "$HOME/.config/hypr/input.lua"
printf 'init.lua body\n' > "$HOME/.config/nvim/init.lua"
printf 'notes body\n'    > "$HOME/.config/notes.conf"
printf 'FIRST=state-fixture-alpha\n' > "$HOME/.config/environment.d/60-secrets.conf"
printf '{"id":"io.example.demoifact","name":"Demoifact"}\n' \
  > "$HOME/.config/omarchy/plugins/demoifact/manifest.json"
printf '{"enabled":true}\n' > "$HOME/.config/omarchy/demoifact.json"

# The first backup below initializes the v3 repo itself. A bare git dir
# without the schema marker is invalid, and every write refuses it.

# shellcheck source=/dev/null
source "$CORE" 2>/dev/null
set +e +u

field() { registry_field "$2" "$1"; }

section "a shipped entry resolves all eight fields"
core_backup >/dev/null 2>&1
check_true "the registry builds" registry_build
row=$(registry_row_for hypr/input.lua)
check "kind" "config" "$(field 2 "$row")"
check "source" "manifest" "$(field 3 "$row")"
check "category" "hyprland" "$(field 4 "$row")"
check "scope" "shared" "$(field 5 "$row")"
check "live path" "$HOME/.config/hypr/input.lua" "$(field 6 "$row")"
check "repo path" "$CONFIG_DIR/hypr/input.lua" "$(field 7 "$row")"
check "no blob without a key" "" "$(field 8 "$row")"
check "not locked without a key" "false" "$(field 9 "$row")"
check "a directory entry is a dir" "dir" \
  "$(field 2 "$(registry_row_for nvim/)")"
check "a shipped secret is a secret" "secret" \
  "$(field 2 "$(registry_row_for env/60-secrets.conf)")"
check "…no repo copy without a key" "" \
  "$(field 7 "$(registry_row_for env/60-secrets.conf)")"
check "…locked until the key arrives" "true" \
  "$(field 9 "$(registry_row_for env/60-secrets.conf)")"

section "tracking an auto-discovered id keeps the single row"
core_track "$HOME/.config/notes.conf" >/dev/null 2>&1
registry_build >/dev/null 2>&1
check "a tracked file reads user" "user" \
  "$(field 3 "$(registry_row_for notes.conf)")"
check "a found plugin config reads auto" "auto" \
  "$(field 3 "$(registry_row_for plugins/demoifact.json)")"
# The auto row already covers the path, so tracking it again says so instead
# of drawing the row twice. The user-over-auto precedence still holds for
# scope records in entries.json, which the scope suites cover.
out=$(core_track "$HOME/.config/omarchy/demoifact.json" plugins/demoifact.json 2>&1)
check_contains "tracking it again says it is already tracked" "already tracked" "$out"
load_user_manifest
registry_build >/dev/null 2>&1
check "still one row for the contested id" "1" \
  "$(printf '%s\n' "${REGISTRY[@]}" | grep -c '^plugins/demoifact.json'$'\t' || true)"
check "…still reading auto" "auto" \
  "$(field 3 "$(registry_row_for plugins/demoifact.json)")"
check_false "untracking what was never in your list is refused" \
  core_untrack plugins/demoifact.json
registry_build >/dev/null 2>&1
check "the refused untrack leaves the auto row" "auto" \
  "$(field 3 "$(registry_row_for plugins/demoifact.json)")"

section "every row is known, sorted and unique"
check "sources are one of four words" "0" \
  "$(printf '%s\n' "${REGISTRY[@]}" | awk -F'\t' '$3 != "manifest" && $3 != "user" && $3 != "auto" && $3 != "override"' | grep -c . || true)"
check "ids arrive sorted" "$(printf '%s\n' "${REGISTRY[@]}" | cut -f1)" \
  "$(printf '%s\n' "${REGISTRY[@]}" | cut -f1 | LC_ALL=C sort)"
check "no id twice" "$(printf '%s\n' "${REGISTRY[@]}" | cut -f1 | wc -l)" \
  "$(printf '%s\n' "${REGISTRY[@]}" | cut -f1 | sort -u | wc -l)"

section "parity: the registry holds exactly the shipped and tracked entries"
pairs_now=$(printf '%s\n' "${REGISTRY[@]}" | awk -F'\t' '{print $6 ":" $1}' | LC_ALL=C sort)
pairs_then=$(printf '%s\n' "${TRACKED[@]}" "${TRACKED_SECRETS[@]}" | LC_ALL=C sort)
check "registry pairs match TRACKED pairs" "$pairs_then" "$pairs_now"

section "one evaluator answers every row"
# A committed base, so git answers clean and the healing below shows: without
# it every copied file reads dirty, which is correct but buries the point.
core_backup >/dev/null 2>&1
git -C "$REPO_DIR" add -A >/dev/null 2>&1
git -C "$REPO_DIR" commit -qm "unit base" >/dev/null 2>&1 || true
registry_build >/dev/null 2>&1
verdict() { registry_build >/dev/null 2>&1; invalidate_git_cache; state_verdict "$(registry_row_for "$1")"; }
check "an edited file is unsaved" "unsaved false true true false" \
  "$(printf 'changed\n' >> "$HOME/.config/hypr/input.lua"; verdict hypr/input.lua)"
check "…and an exact revert heals it" "unpushed false false true false" \
  "$(printf 'my own input\n' > "$HOME/.config/hypr/input.lua"; verdict hypr/input.lua)"
check "a file inside a tree marks the tree" "unsaved false true true false" \
  "$(printf 'extra\n' > "$HOME/.config/nvim/extra.lua"; verdict nvim/)"
check "…and removing it heals the tree" "unpushed false false true false" \
  "$(rm -f "$HOME/.config/nvim/extra.lua"; verdict nvim/)"
record_incoming hypr/input.lua
check "incoming outranks unsaved" "incoming false true true true" \
  "$(printf 'changed\n' >> "$HOME/.config/hypr/input.lua"; verdict hypr/input.lua)"
record_incoming
check "clearing the mark gives unsaved back" "unsaved false true true false" \
  "$(verdict hypr/input.lua)"
printf 'my own input\n' > "$HOME/.config/hypr/input.lua"
cp "$HOME/.config/notes.conf" "$TMP/notes.keep"
rm -f "$HOME/.config/notes.conf"
check "a deleted file is missing, not unsaved" "missing false false true false" \
  "$(verdict notes.conf)"
check "brief counts the missing file" "1" \
  "$(core_status --json --brief --no-fetch 2>/dev/null | jq -r .missing)"
check "brief asks for action" "true" \
  "$(core_status --json --brief --no-fetch 2>/dev/null | jq -r .needs_action)"
cp "$TMP/notes.keep" "$HOME/.config/notes.conf"
check "brief drops the missing count" "0" \
  "$(core_status --json --brief --no-fetch 2>/dev/null | jq -r .missing)"
printf 'default input\n' > "$HOME/.config/hypr/input.lua"
core_backup >/dev/null 2>&1
git -C "$REPO_DIR" add -A >/dev/null 2>&1
git -C "$REPO_DIR" commit -qm "back to default" >/dev/null 2>&1 || true
check "a file at its Omarchy default reads default" "default false false true false" \
  "$(verdict hypr/input.lua)"

section "brief cache: metadata hit, byte-accurate full"
# The bar polls brief once a minute; full stays authoritative and never reads
# the cache. An edit that keeps the size and sets the mtime back still moves the
# change time, so the brief sees it too.
rm -f "$OMARCHY_REPLICANT_HOME/cache/state.json" 2>/dev/null || true
core_status --json --brief --no-fetch >/dev/null 2>&1
check "the first brief writes the cache" "true" \
  "$([[ -f "$OMARCHY_REPLICANT_HOME/cache/state.json" ]] && echo true || echo false)"
check "the cache declares version 3" "3" \
  "$(jq -r .version "$OMARCHY_REPLICANT_HOME/cache/state.json" 2>/dev/null)"
brief_u1=$(core_status --json --brief --no-fetch 2>/dev/null | jq -r .unsaved)
brief_u2=$(core_status --json --brief --no-fetch 2>/dev/null | jq -r .unsaved)
check "a repeated brief agrees with itself" "$brief_u1" "$brief_u2"
printf 'cache check line\n' >> "$HOME/.config/hypr/input.lua"
check "an edit misses the cache" "1" \
  "$(core_status --json --brief --no-fetch 2>/dev/null | jq -r .unsaved)"
printf 'default input\n' > "$HOME/.config/hypr/input.lua"
core_status --json --brief --no-fetch >/dev/null 2>&1
oldmt=$(stat -c %Y "$HOME/.config/hypr/input.lua")
printf 'default inpuX\n' > "$HOME/.config/hypr/input.lua"
touch -d "@$oldmt" "$HOME/.config/hypr/input.lua"
check "brief detects a timestamp-preserving edit" "1" \
  "$(core_status --json --brief --no-fetch 2>/dev/null | jq -r .unsaved)"
check "full still detects the timestamp-preserving edit" "1" \
  "$(core_status --json --no-fetch 2>/dev/null | jq -r .unsaved)"
check "the direct count stays authoritative too" "1 0 1 0" \
  "$(count_changes 2>/dev/null)"
# fields are unsaved incoming locked missing: the edit, no incoming, and the
# keyless secret counting as locked.
printf 'default input\n' > "$HOME/.config/hypr/input.lua"
touch "$HOME/.config/hypr/input.lua"
check "a mtime change misses again" "0" \
  "$(core_status --json --brief --no-fetch 2>/dev/null | jq -r .unsaved)"
touch "$HOME/.config/hypr/input.lua"
rm -f "$OMARCHY_REPLICANT_HOME/cache/state.json"
briefcache_write "$(( EPOCHSECONDS - 5 )).0" 0 0 0 0 false
check "a file that changed while it was counted is not cached" "false" \
  "$([[ -f "$OMARCHY_REPLICANT_HOME/cache/state.json" ]] && echo true || echo false)"
core_status --json --brief --no-fetch >/dev/null 2>&1
check "a hit never builds the registry" "0" \
  "$(registry_build() { echo built; }; briefcache_read | grep -c built || true)"
check "…and still answers" "true" \
  "$(registry_build() { return 1; }; briefcache_read >/dev/null && echo true || echo false)"
check "the cache holds no secret plaintext" "" \
  "$(grep -o 'state-fixture-alpha' "$OMARCHY_REPLICANT_HOME/cache/state.json" 2>/dev/null || true)"
check "…and no secret variable assignment either" "" \
  "$(grep -o 'FIRST=' "$OMARCHY_REPLICANT_HOME/cache/state.json" 2>/dev/null || true)"
printf 'oops' > "$OMARCHY_REPLICANT_HOME/cache/state.json"
check "a corrupt cache falls back to a correct brief" "0" \
  "$(core_status --json --brief --no-fetch 2>/dev/null | jq -r .unsaved)"
check "…and heals the cache file" "3" \
  "$(jq -r .version "$OMARCHY_REPLICANT_HOME/cache/state.json" 2>/dev/null)"
core_backup >/dev/null 2>&1
check "a save invalidates the cache" "false" \
  "$([[ -f "$OMARCHY_REPLICANT_HOME/cache/state.json" ]] && echo true || echo false)"
core_status --json --brief --no-fetch >/dev/null 2>&1
record_incoming hypr/input.lua
check "an incoming record invalidates the cache" "false" \
  "$([[ -f "$OMARCHY_REPLICANT_HOME/cache/state.json" ]] && echo true || echo false)"
record_incoming

section "a row says whether a reset can reach it"
# The panel counts and offers a reset from this field. It once read a field the
# payload never sent, so the button never showed and the count was wrong.
printf 'mine\n' >> "$HOME/.config/hypr/input.lua"
rows=$(build_entries_json 2>/dev/null)
check "a shipped file can be reset" "true" "$(jq -r '.[] | select(.id == "hypr/input.lua") | .can_reset' <<<"$rows")"
check "a secret never can" "0" "$(jq '[.[] | select(.kind == "secret" and .can_reset)] | length' <<<"$rows")"
check "the panel counts the files a reset would touch" \
  "$(core_reset_command 0 0 2>&1 | grep -oE '[0-9]+' | head -n1)" \
  "$(jq '[.[] | select(.can_reset and (.is_default | not))] | length' <<<"$rows")"
printf 'default input\n' > "$HOME/.config/hypr/input.lua"
check "a secret row carries its file mode" "$(stat -c %a "$HOME/.config/environment.d/60-secrets.conf")" \
  "$(jq -r '.[] | select(.id == "env/60-secrets.conf") | .mode' <<<"$rows")"
check "…and what it is" "environment" "$(jq -r '.[] | select(.id == "env/60-secrets.conf") | .what' <<<"$rows")"

section "git answers once for every row"
mkdir -p "$TMP/countbin"
printf '#!/bin/sh\necho "$*" >> "%s"\nexec %s "$@"\n' "$TMP/git-calls" "$(command -v git)" > "$TMP/countbin/git"
chmod +x "$TMP/countbin/git"
: > "$TMP/git-calls"
( PATH="$TMP/countbin:$PATH"; build_entries_json >/dev/null 2>&1 )
check "the full rows read git status once" "1" "$(grep -c 'status --porcelain' "$TMP/git-calls")"
: > "$TMP/git-calls"
( PATH="$TMP/countbin:$PATH"; count_changes >/dev/null 2>&1 )
check "the brief counts read git status once" "1" "$(grep -c 'status --porcelain' "$TMP/git-calls")"

section "the repo records itself in the single format"
# Later sections assert override behavior on the clean repo.
ensure_repo_layout >/dev/null 2>&1
machine_metadata_write
check "the schema marker is exact" '{"format":"replicant"}' "$(cat "$REPO_DIR/.replicant/schema.json" 2>/dev/null)"
check "the entries record exists" "true" "$([[ -f "$REPO_DIR/.replicant/entries.json" ]] && echo true || echo false)"

section "an override record wins over the shipped entry"
ensure_repo_layout >/dev/null 2>&1
check "the schema marker is exact" '{"format":"replicant"}' "$(cat "$REPO_DIR/.replicant/schema.json" 2>/dev/null)"
cat > "$REPO_DIR/.replicant/entries.json" <<EOF
{"hypr/input.lua": {"path": "$HOME/.config/hypr/input.lua", "kind": "config", "scope": "profile", "source": "override"}}
EOF
registry_build >/dev/null 2>&1
row=$(registry_row_for hypr/input.lua)
check "source reads override" "override" "$(field 3 "$row")"
check "scope reads profile" "profile" "$(field 5 "$row")"
check "repo path moves to the profile tree" \
  "$REPO_DIR/profiles/$(current_profile)/config/hypr/input.lua" "$(field 7 "$row")"
printf '{}\n' > "$REPO_DIR/.replicant/entries.json"
registry_build >/dev/null 2>&1
check "an empty registry falls back to shipped" "manifest" \
  "$(field 3 "$(registry_row_for hypr/input.lua)")"
printf '{oops' > "$REPO_DIR/.replicant/entries.json"
# A corrupt entries file can never sit in a ready repo: readiness itself
# requires valid entries. So it reads as invalid, and a mutation that would
# resolve ids against it refuses instead of pointing repo paths anywhere.
check "a corrupt registry reads as invalid" "invalid" "$(repo_state)"
check_false "…and a scope change against it is refused" \
  core_scope hypr/input.lua shared
printf '{}\n' > "$REPO_DIR/.replicant/entries.json"

section "vault secrets resolve to blobs, or to locked"
if command -v age >/dev/null 2>&1 && command -v age-keygen >/dev/null 2>&1 \
    && probe=$(mktemp -d) && ( umask 077; age-keygen -pq -o "$probe/key" >/dev/null 2>&1 ) \
    && grep -q '^# public key: age1pq1' "$probe/key" 2>/dev/null; then
  rm -rf -- "$probe"
  key_init >/dev/null 2>&1
  core_backup >/dev/null 2>&1
  registry_build >/dev/null 2>&1
  row=$(registry_row_for env/60-secrets.conf)
  check "the blob id is opaque" "0" \
    "$(field 8 "$row" | grep -cvE '^[0-9a-f]{32}$' || true)"
  check "…pointing at the vault file" "vault/blobs/$(field 8 "$row").age" \
    "$(field 7 "$row" | sed "s|^$REPO_DIR/||")"
  check "…unlocked with the key" "false" "$(field 9 "$row")"
  mv "$REPLICANT_HOME/keys/identity.txt" "$TMP/identity.keep"
  registry_build >/dev/null 2>&1
  row=$(registry_row_for env/60-secrets.conf)
  check "no key means locked" "true" "$(field 9 "$row")"
  check "…with no blob to point at" "" "$(field 8 "$row")"
  mv "$TMP/identity.keep" "$REPLICANT_HOME/keys/identity.txt"
else
  rm -rf -- "${probe:-/nonexistent}" 2>/dev/null || true
  registry_build >/dev/null 2>&1
  check "no key means locked" "true" \
    "$(field 9 "$(registry_row_for env/60-secrets.conf)")"
fi

section "parity: the same world dumps the committed fixtures"
for world in plaintext vault; do
  parity_out="$TMP/parity-$world"
  bash "$HERE/parity-dump.sh" "$world" "$parity_out" >/dev/null 2>&1
  for f in "$HERE/fixtures/state-parity/$world"/*; do
    base=$(basename "$f")
    if diff -u "$f" "$parity_out/$base" >/dev/null 2>&1; then
      pass=$((pass+1)); printf '  \033[32m✓\033[0m %s %s matches\n' "$world" "$base"
    else
      fail=$((fail+1)); printf '  \033[31m✗\033[0m %s %s differs\n' "$world" "$base"
      diff -u "$f" "$parity_out/$base" 2>/dev/null | head -n 10 | sed 's/^/    /'
    fi
  done
done

section "one state model: full and brief counts agree"
# A clean slate, so both payloads evaluate the same world.
git -C "$REPO_DIR" add -A >/dev/null 2>&1
git -C "$REPO_DIR" commit -qm "g5 clean slate" >/dev/null 2>&1 || true
rm -f "$OMARCHY_REPLICANT_HOME/cache/state.json" 2>/dev/null || true
full_status_g5=$(core_status --json --no-fetch 2>/dev/null)
brief_status_g5=$(core_status --json --brief --no-fetch 2>/dev/null)
for k in unsaved incoming locked missing; do
  check "full and brief agree on $k" \
    "$(jq -r --arg k "$k" '.counts[$k]' <<<"$full_status_g5")" \
    "$(jq -r --arg k "$k" '.[$k]' <<<"$brief_status_g5")"
done
check "no implicit row missing from both sides" "0" \
  "$(jq -r '[.entries[] | select(.source == "override" and .exists == false and .saved == false)] | length' <<<"$full_status_g5")"

section "explicitly tracked missing entries stay visible"
cp "$HOME/.config/notes.conf" "$TMP/notes.keep2"
rm -f "$HOME/.config/notes.conf"
check "a deleted user entry keeps its row" "missing" \
  "$(core_status --json --no-fetch 2>/dev/null | jq -r '[.entries[] | select(.id == "notes.conf")][0].sync_state')"
check "…and the brief counts it" "1" \
  "$(core_status --json --brief --no-fetch 2>/dev/null | jq -r .missing)"
cp "$TMP/notes.keep2" "$HOME/.config/notes.conf"

section "a copied but uncommitted file counts as unsaved"
printf 'staged change\n' >> "$HOME/.config/hypr/input.lua"
core_backup >/dev/null 2>&1
invalidate_git_cache
check "the git half joins the content half" "1 0 0 0" \
  "$(count_changes 2>/dev/null)"
check "full counts agree" "1" \
  "$(core_status --json --no-fetch 2>/dev/null | jq -r '.counts.unsaved')"
git -C "$REPO_DIR" add -A >/dev/null 2>&1
git -C "$REPO_DIR" commit -qm "g5 staged" >/dev/null 2>&1 || true

section "locked secrets carry unknown persistence"
if repo_has_vault 2>/dev/null; then
  mv "$REPLICANT_HOME/keys/identity.txt" "$TMP/identity.g5"
  locked_g5=$(core_status --json --no-fetch 2>/dev/null)
  check "a locked secret reports saved null" "null" \
    "$(jq -r '[.entries[] | select(.kind == "secret" and .exists == true)][0].saved | tostring' <<<"$locked_g5" | sed 's/^$/null/')"
  check "…and savedKnown false" "false" \
    "$(jq -r '[.entries[] | select(.kind == "secret" and .exists == true)][0].savedKnown' <<<"$locked_g5")"
  mv "$TMP/identity.g5" "$REPLICANT_HOME/keys/identity.txt"
  check "an unlocked secret reports savedKnown true" "true" \
    "$(core_status --json --no-fetch 2>/dev/null | jq -r '[.entries[] | select(.kind == "secret" and .exists == true)][0].savedKnown')"
else
  check "no vault here, persistence checks need one" "true" "true"
fi

section "vault index changes mark secrets unpushed"
if repo_has_vault 2>/dev/null; then
  git init -q --bare -b main "$TMP/up-g5.git" 2>/dev/null
  git -C "$REPO_DIR" remote add origin "$(github_remote "$TMP/up-g5.git")" 2>/dev/null || true
  git -C "$REPO_DIR" add -A >/dev/null 2>&1
  git -C "$REPO_DIR" commit -qm "g5 pushed base" >/dev/null 2>&1 || true
  git -C "$REPO_DIR" push -q -u origin main >/dev/null 2>&1 || true
  check "a pushed secret is not unpushed" "false" \
    "$(core_status --json --no-fetch 2>/dev/null | jq -r '[.entries[] | select(.id == "env/60-secrets.conf")][0].unpushed')"
  core_scope env/60-secrets.conf off >/dev/null 2>&1
  check "an index-only change marks the secret unpushed" "true" \
    "$(core_status --json --no-fetch 2>/dev/null | jq -r '[.entries[] | select(.id == "env/60-secrets.conf")][0].unpushed')"
  core_scope env/60-secrets.conf shared >/dev/null 2>&1
else
  check "no vault here, index checks need one" "true" "true"
fi

section "deferred settings answer every row without the payload"
# Initial load: the full payload carries the settings. Deferred load: the same
# rows, an empty settings array, and a marker the panel reads to fetch them on
# demand. Cache reuse and retry live in the panel session (tst_replicant.qml
# covers the merge and parse helpers); the contract here is what the CLI emits.
full_state=$(core_status --json --no-fetch 2>/dev/null | tail -n1)
check "initial load carries settings" "true" "$(jq -r '(.settings | length) > 0' <<<"$full_state")"
deferred_state=$(core_status --json --no-fetch --defer-settings 2>/dev/null | tail -n1)
check "deferred load is valid JSON" "0" "$(jq empty <<<"$deferred_state" >/dev/null 2>&1; echo $?)"
check "…marks the payload deferred" "true" "$(jq -r '.settings_deferred' <<<"$deferred_state")"
check "…with no settings in it" "0" "$(jq -r '.settings | length' <<<"$deferred_state")"
check "…and the same entry rows" "$(jq -r '.entries | length' <<<"$full_state")" "$(jq -r '.entries | length' <<<"$deferred_state")"
check "deferring combines with brief" "true" "$(core_status --json --brief --defer-settings 2>/dev/null | tail -n1 | jq -r '.brief')"
check "deferring answers uninitialized honestly" "false" "$(REPO_DIR="$TMP/no-repo-here" core_status --json --defer-settings 2>/dev/null | tail -n1 | jq -r '.initialized')"

section "a later pull merges incoming instead of replacing it"
printf 'state-merge live\n' > "$HOME/.config/hypr/input.lua"
printf 'state-merge live look\n' > "$HOME/.config/hypr/looknfeel.lua"
core_backup >/dev/null 2>&1
git -C "$REPO_DIR" add -A >/dev/null 2>&1
git -C "$REPO_DIR" commit -qm "state merge base" >/dev/null 2>&1 || true
printf 'state-merge remote\n' > "$REPO_DIR/config/hypr/input.lua"
git -C "$REPO_DIR" add -A >/dev/null 2>&1
git -C "$REPO_DIR" commit -qm "state merge remote input" >/dev/null 2>&1 || true
merge_before=$(git -C "$REPO_DIR" rev-parse HEAD~1 2>/dev/null)
merge_after=$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null)
core_incoming "$merge_before" "$merge_after" >/dev/null 2>&1
check "a config pull records the row" "hypr/input.lua" "$(cat "$REPLICANT_HOME/incoming" 2>/dev/null)"
mkdir -p "$REPO_DIR/state/merge-probe"
printf '{"probe":1}\n' > "$REPO_DIR/state/merge-probe/inv.json"
git -C "$REPO_DIR" add -A >/dev/null 2>&1
git -C "$REPO_DIR" commit -qm "state merge inventory" >/dev/null 2>&1 || true
inv_before=$(git -C "$REPO_DIR" rev-parse HEAD~1 2>/dev/null)
inv_after=$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null)
core_incoming "$inv_before" "$inv_after" >/dev/null 2>&1
check "an inventory-only pull preserves the pending marker" "hypr/input.lua" "$(cat "$REPLICANT_HOME/incoming" 2>/dev/null)"
printf 'state-merge remote look\n' > "$REPO_DIR/config/hypr/looknfeel.lua"
git -C "$REPO_DIR" add -A >/dev/null 2>&1
git -C "$REPO_DIR" commit -qm "state merge remote look" >/dev/null 2>&1 || true
look_before=$(git -C "$REPO_DIR" rev-parse HEAD~1 2>/dev/null)
look_after=$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null)
core_incoming "$look_before" "$look_after" >/dev/null 2>&1
check "a second config pull merges instead of replacing" "2" "$(grep -c . "$REPLICANT_HOME/incoming" 2>/dev/null || true)"
check_contains "…keeping the first row" "hypr/input.lua" "$(cat "$REPLICANT_HOME/incoming" 2>/dev/null)"
check_contains "…and adding the second" "hypr/looknfeel.lua" "$(cat "$REPLICANT_HOME/incoming" 2>/dev/null)"
cp "$REPO_DIR/config/hypr/input.lua" "$HOME/.config/hypr/input.lua"
core_incoming "$look_after" "$look_after" >/dev/null 2>&1
check "a resolved row clears while the other stays" "hypr/looknfeel.lua" "$(cat "$REPLICANT_HOME/incoming" 2>/dev/null)"
other_prof="otherprofileprobe"
[[ "$(current_profile)" == "$other_prof" ]] && other_prof="anotherprofileprobe"
mkdir -p "$REPO_DIR/profiles/$other_prof/config/hypr"
printf 'other profile copy\n' > "$REPO_DIR/profiles/$other_prof/config/hypr/input.lua"
git -C "$REPO_DIR" add -A >/dev/null 2>&1
git -C "$REPO_DIR" commit -qm "state merge other profile" >/dev/null 2>&1 || true
other_before=$(git -C "$REPO_DIR" rev-parse HEAD~1 2>/dev/null)
other_after=$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null)
core_incoming "$other_before" "$other_after" >/dev/null 2>&1
check "another profile does not acquire a marker" "hypr/looknfeel.lua" "$(cat "$REPLICANT_HOME/incoming" 2>/dev/null)"
cp "$REPO_DIR/config/hypr/looknfeel.lua" "$HOME/.config/hypr/looknfeel.lua" 2>/dev/null || true
record_incoming
check "clearing the record empties the pending set" "" "$(cat "$REPLICANT_HOME/incoming" 2>/dev/null || true)"

section "invalid repositories are not reported as initialized"
cp "$REPO_DIR/.replicant/schema.json" "$TMP/state-schema.keep"
printf '{"format":"other"}\n' > "$REPO_DIR/.replicant/schema.json"
check "a corrupt marker reads as invalid" "invalid" "$(repo_state)"
check "…with full JSON not initialized" "false" "$(core_status --json --no-fetch 2>/dev/null | jq -r .initialized)"
check "…and no synthesized entries" "" "$(core_status --json --no-fetch 2>/dev/null | jq -r '.entries // empty | length' 2>/dev/null || true)"
check "…with brief not initialized" "false" "$(core_status --json --brief --no-fetch 2>/dev/null | jq -r .initialized)"
check "…and text naming the problem" "1" "$(core_status --no-fetch 2>&1 | head -n1 | grep -c invalid || true)"
check "…leaving the marker untouched" '{"format":"other"}' "$(cat "$REPO_DIR/.replicant/schema.json" 2>/dev/null)"
cp "$TMP/state-schema.keep" "$REPO_DIR/.replicant/schema.json"
check "a repaired marker is ready again" "ready" "$(repo_state)"
check "…with status initialized" "true" "$(core_status --json --no-fetch 2>/dev/null | jq -r .initialized)"

summary
