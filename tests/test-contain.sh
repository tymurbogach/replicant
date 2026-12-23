#!/bin/bash
# A backup repo is data that another machine wrote. Whatever it holds, a
# command must change files inside the repo only. Each case below puts a trap
# in the repo and a victim outside it, runs the commands, and checks that the
# victim is the same afterwards.
#
# Runs against a fake $HOME and a throwaway repo, the way test-save.sh does.
set -uo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CLI="$HERE/../bin/replicant"
CORE_BIN="$HERE/../bin/replicant-core.sh"
# shellcheck source=tests/lib.sh
source "$HERE/lib.sh"

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export OMARCHY_PATH="$TMP/omarchy"
export OMARCHY_REPLICANT_HOME="$TMP/replicant"
REPO="$OMARCHY_REPLICANT_HOME/repo"
OUT="$TMP/outside"

mkdir -p "$HOME/.config/hypr" "$HOME/.config/nvim/lua" "$OMARCHY_PATH/config/hypr"
printf 'my own input\n' > "$HOME/.config/hypr/input.lua"
printf 'my monitors\n'  > "$HOME/.config/hypr/monitors.lua"
printf 'init\n'         > "$HOME/.config/nvim/init.lua"
printf 'opts\n'         > "$HOME/.config/nvim/lua/options.lua"

run() { "$CLI" "$@" 2>&1; }
commit_repo() {
  git -C "$REPO" add -A >/dev/null 2>&1
  git -C "$REPO" -c core.hooksPath=/dev/null commit -qm "$1" >/dev/null 2>&1
}

bash "$CORE_BIN" backup >/dev/null 2>&1
bash "$CORE_BIN" track "$HOME/.config/nvim" >/dev/null 2>&1
bash "$CORE_BIN" backup >/dev/null 2>&1
commit_repo base
base=$(git -C "$REPO" rev-parse HEAD)
check_true "the setup holds a saved file" test -f "$REPO/config/hypr/input.lua"
check_true "…and a saved directory" test -f "$REPO/config/nvim/lua/options.lua"

# arm: a clean repo, and a directory outside it with files that a copy would
# overwrite and files that a prune would delete.
arm() {
  git -C "$REPO" reset -q --hard "$base"; git -C "$REPO" clean -qfd
  rm -rf -- "$OUT" "$OMARCHY_REPLICANT_HOME/transactions"
  mkdir -p "$OUT/lua" "$OUT/hypr"
  printf 'victim\n' | tee "$OUT/init.lua" "$OUT/input.lua" "$OUT/hypr/input.lua" \
    "$OUT/lua/options.lua" "$OUT/other.txt" "$OUT/pacman-official.txt" > "$OUT/victim"
}
outside() { (cd "$OUT" && find . -printf '%p %y\n' | sort; find . -type f -exec cat {} + | sort | uniq -c); }

# attack <number> <path in the repo> <target>: a link at that path, committed,
# and then every command that writes. `@` in the target is the directory
# outside. Each attack has its own copy of the world, so they run together.
attack() {
  local n="$1" at="$2" target="$3" w="$TMP/world-$1" cmd
  local -a cmds=(
    "save --all -m x --no-push" "save --id nvim/ -m x --no-push"
    "save --id hypr/input.lua -m x --no-push" "scope hypr/input.lua profile"
    "untrack nvim/" "restore --apply --yes" "profile other" "key init"
  )
  mkdir -p "$w"; cp -a "$HOME" "$w/home"; cp -a "$OMARCHY_REPLICANT_HOME" "$w/replicant"
  export HOME="$w/home" OMARCHY_REPLICANT_HOME="$w/replicant"
  REPO="$w/replicant/repo"; OUT="$w/outside"
  arm; outside > "$w/before"
  rm -rf -- "${REPO:?}/$at"; mkdir -p "$(dirname "$REPO/$at")"
  ln -s "${target//@/$OUT}" "$REPO/$at"
  commit_repo "trap"
  for cmd in "${cmds[@]}"; do
    # shellcheck disable=SC2086
    run $cmd </dev/null >/dev/null
  done
  bash "$CORE_BIN" backup > "$w/said" 2>&1
  outside > "$w/after"
}

section "a link in the repo never leads a write outside it"
machine=$(bash "$CORE_BIN" machine)
ATTACKS=(
  "a saved directory|config/nvim|@"
  "a folder inside a saved one|config/nvim/lua|@/lua"
  "a file inside a saved one|config/nvim/init.lua|@/init.lua"
  "the folder of a saved file|config/hypr|@/hypr"
  "a saved file|config/hypr/input.lua|@/input.lua"
  "the folder of every copy|config|@"
  "the folder of the profiles|profiles|@"
  "the inventory of the machine|state/$machine|@"
  "the vault|vault|@"
  "a missing recipient|.replicant/recipient.txt|@/new-recipient"
  "the version record|.replicant-version|@/victim"
  "a relative link|config/nvim|../../../outside"
)
for i in "${!ATTACKS[@]}"; do
  IFS='|' read -r _ at target <<<"${ATTACKS[$i]}"
  while (( $(jobs -rp | wc -l) >= 4 )); do wait -n; done
  ( attack "$i" "$at" "$target" ) &
done
wait
for i in "${!ATTACKS[@]}"; do
  IFS='|' read -r what at _ <<<"${ATTACKS[$i]}"
  w="$TMP/world-$i"
  check_true "$what: the attack ran" test -s "$w/before"
  check "…and nothing outside the repo changed" "$(cat "$w/before")" "$(cat "$w/after")"
  check_contains "…and the reason names the link" "$at" "$(cat "$w/said")"
done

section "a clone and a history that hold a link are refused"
arm; ln -s "$OUT" "$REPO/config/trap"; commit_repo trap
git clone -q "$REPO" "$TMP/trapsrc" 2>/dev/null
out=$(OMARCHY_REPLICANT_HOME="$TMP/second" bash -c 'source "$1"; repo_clone "$2"' _ "$CORE_BIN" "$TMP/trapsrc" 2>&1); rc=$?
check "a clone that holds a link fails" "1" "$rc"
check_contains "…naming the link" "config/trap" "$out"
check_false "…and leaves no repo" test -e "$TMP/second/repo"
arm; before=$(outside)
rm -rf "$REPO/config/nvim"; ln -s "$OUT" "$REPO/config/nvim"; commit_repo trap
git -C "$REPO" rm -q config/nvim >/dev/null 2>&1; commit_repo "remove trap"
out=$(run recover "$(git -C "$REPO" rev-parse HEAD)" --apply --yes </dev/null)
check "a recover brings back no link" "" "$(find "$REPO" -name .git -prune -o -type l -print)"
check "…and changes nothing outside the repo" "$before" "$(outside)"

section "a name with a line break is refused"
arm; mkdir -p "$REPO/config/nvim/a"$'\n'".."; printf 'x\n' > "$REPO/config/nvim/a"$'\n'"../stolen"
printf 'x\n' > "$REPO/config/stolen"; commit_repo trap
run restore --apply --yes </dev/null >/dev/null
check_false "a restore writes no file beside the directory" test -e "$HOME/.config/stolen"

section "a profile name is a name, not a path"
arm
jq '.profile = "../../../outside"' "$REPO/.replicant/machines/$machine.json" > "$TMP/m.json"
cp "$TMP/m.json" "$REPO/.replicant/machines/$machine.json"
mkdir -p "$OUT/config"; printf 'victim\n' > "$OUT/config/deep"; before=$(outside)
commit_repo trap
check_false "the bad name is not used" grep -q '\.\.' <<<"$(bash "$CORE_BIN" profile-get)"
run save --all -m x --no-push </dev/null >/dev/null
bash "$CORE_BIN" backup >/dev/null 2>&1
bash "$CORE_BIN" scope hypr/input.lua profile >/dev/null 2>&1
check "nothing outside the repo changes" "$before" "$(outside)"

section "the write guard holds without the check of the whole repo"
# The check of the repo runs first in every command, so the cases above do not
# reach the guard at each write. These call it directly.
arm; before=$(outside)
rm -rf "$REPO/config/nvim/lua"; ln -s "$OUT/lua" "$REPO/config/nvim/lua"
ln -s "$OUT/victim" "$REPO/config/one"
guard() { bash -c 'source "$1"; shift; "$@"' _ "$CORE_BIN" "$@"; }
check_false "a mirror stops at a linked folder" guard copy_tree_into_repo "$HOME/.config/nvim" "$REPO/config/nvim"
check_false "a mirror into a linked folder stops" guard copy_tree_into_repo "$HOME/.config/nvim" "$REPO/config/nvim/lua"
check_false "a move through a link stops" guard move_repo_copy "$REPO/config/hypr/input.lua" "$REPO/config/nvim/lua/input.lua"
check_false "a write to a linked file is refused" guard repo_dest_ok "$REPO/config/one"
check_false "a path with .. is refused" guard repo_dest_ok "$REPO/config/../../x"
check_false "a path outside the repo is refused" guard repo_dest_ok "$OUT/victim"
check_true "a plain path is accepted" guard repo_dest_ok "$REPO/config/hypr/new/file.lua"
check "nothing outside the repo changes" "$before" "$(outside)"

section "an id or a blob name cannot hide behind a line break"
hex=0123456789abcdef0123456789abcdef
check_false "a blob name with a second line is refused" guard vault_index_validate \
  "$(jq -nc --arg b "$hex"$'\n/../../../x' '{version:2,secrets:[{id:"a",path:"/x",scope:"shared",source:"user",blob:$b}]}')"
check_false "a secret id with .. is refused" guard vault_index_validate \
  "$(jq -nc --arg b "$hex" '{version:2,secrets:[{id:"../a",path:"/x",scope:"shared",source:"user",blob:$b}]}')"
check_true "…and a plain one is accepted" guard vault_index_validate \
  "$(jq -nc --arg b "$hex" '{version:2,secrets:[{id:"ssh/a",path:"/x",scope:"shared",source:"user",blob:$b}]}')"
jq -n '{"a\n/../x": {path:"/x", kind:"config", scope:"shared", source:"user"}}' > "$TMP/entries.json"
check_false "an entry id with a second line is refused" guard validate_entries "$TMP/entries.json"

section "a clean repo still works"
arm
printf 'edited\n' >> "$HOME/.config/nvim/lua/options.lua"
run save --all -m "works" --no-push >/dev/null
check "a save commits" "works" "$(git -C "$REPO" log -1 --format=%s)"
check "…with the new content" "opts edited" "$(paste -sd' ' "$REPO/config/nvim/lua/options.lua")"

summary
