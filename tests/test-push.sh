#!/bin/bash
# Where a backup goes. The repo holds a person's secrets, so every command that
# pushes must send it to one private repo on github.com, and to the same one it
# asked GitHub about. Each case here checks both ends: the command says why it
# stopped, and the other repo received nothing.
set -uo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CLI="$HERE/../bin/replicant"
# shellcheck source=tests/lib.sh
source "$HERE/lib.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export OMARCHY_REPLICANT_HOME="$TMP/replicant"
REPO="$OMARCHY_REPLICANT_HOME/repo"
mkdir -p "$HOME/.config/hypr"
printf '%s\n' '-- input' > "$HOME/.config/hypr/input.lua"
printf 'general {}\n' > "$HOME/.config/hypr/hyprlock.conf"

DATA="$TMP/data.git"; git init -q --bare -b main "$DATA"
OTHER="$TMP/other.git"; git init -q --bare -b main "$OTHER"
ORIGIN="$(github_remote "$DATA")"
github_remote "$OTHER" >/dev/null

run() { "$CLI" "$@" 2>&1; }
tip() { git --git-dir="$1" rev-parse -q --verify main 2>/dev/null || echo none; }
drop_journals() {
  local id
  for id in $(run tx list 2>/dev/null | cut -f1); do run tx discard "$id" --force >/dev/null; done
}
# reset_remote: one remote, no rewrite rules, everything pushed.
reset_remote() {
  local key
  for key in $(git -C "$REPO" config --local --name-only --get-regexp '^(url\.|remote\.pushdefault|branch\..*\.pushremote)' | sort -u); do
    git -C "$REPO" config --local --unset-all "$key"
  done
  git -C "$REPO" remote | xargs -r -n1 git -C "$REPO" remote remove
  git -C "$REPO" remote add origin "$ORIGIN"
  git -C "$REPO" push -q -u origin main
  drop_journals
}
n=0
# shape and bulk change the scope of one file, each time to the other value.
LOCK=shared
other_scope() { if [[ "$LOCK" == shared ]]; then echo profile; else echo shared; fi; }
shape() { local to rc=0; to=$(other_scope); run scope hypr/hyprlock.conf "$to" || rc=$?; LOCK="$to"; return "$rc"; }
bulk() { run bulk scope --scope "$(other_scope)" -- hypr/hyprlock.conf hypr/input.lua; }
edit() { n=$((n + 1)); printf -- '-- edit %s\n' "$n" >> "$HOME/.config/hypr/input.lua"; }

run init >/dev/null; run save --all --auto >/dev/null
[[ -d "$REPO/.git" ]] || { echo "test-push: no repo to test with" >&2; exit 1; }
reset_remote

section "a private repo receives every kind of push"
edit; out=$(run save --all --auto); rc=$?
check "save pushes" "0" "$rc"
check "…and the tracking branch moves with it" "0" "$(git -C "$REPO" rev-list --count '@{u}..HEAD')"
check "…to the repo that was asked about" "$(git -C "$REPO" rev-parse HEAD)" "$(tip "$DATA")"
shape >/dev/null; rc=$?
check "a scope change pushes" "0" "$rc"
check "…to the same repo" "$(git -C "$REPO" rev-parse HEAD)" "$(tip "$DATA")"
edit; run save --all --auto --no-push >/dev/null; run push >/dev/null; rc=$?
check "push pushes" "0" "$rc"
check "…to the same repo" "$(git -C "$REPO" rev-parse HEAD)" "$(tip "$DATA")"
LOCK_NEXT=$(other_scope); bulk >/dev/null; rc=$?; LOCK="$LOCK_NEXT"
check "a bulk change pushes" "0" "$rc"
check "…to the same repo" "$(git -C "$REPO" rev-parse HEAD)" "$(tip "$DATA")"

# refused <what> <needle>: with the remote broken in one way, every command
# that pushes stops, keeps its work here, and sends nothing to either repo.
refused() {
  local what="$1" needle="$2" data other head out rc id
  data="$(tip "$DATA")"; other="$(tip "$OTHER")"
  # Journal ids are random, so an older journal could be the first in the list.
  drop_journals
  edit; rc=0; out=$(run save --all --auto) || rc=$?
  check "$what: save fails" "1" "$rc"
  check_contains "…naming the reason" "$needle" "$out"
  check_contains "…and keeps the commit here" "Saved locally" "$out"
  check "…without the advice for a rejected push" "0" "$(grep -c 'Another machine may' <<<"$out" || true)"
  id="$(run tx list | cut -f1 | head -n1)"
  rc=0; out=$(run tx resume "$id") || rc=$?
  check "$what: tx resume fails" "1" "$rc"
  check_contains "…naming the reason" "$needle" "$out"
  rc=0; out=$(run push) || rc=$?
  check "$what: push fails" "1" "$rc"
  check_contains "…naming the reason" "$needle" "$out"
  rc=0; shape > "$TMP/out" || rc=$?; out=$(<"$TMP/out")
  check "$what: a scope change fails" "1" "$rc"
  check_contains "…naming the reason" "$needle" "$out"
  head="$(git -C "$REPO" rev-parse HEAD)"
  rc=0; out=$(bulk) || rc=$?
  check "$what: a bulk change fails" "1" "$rc"
  check_contains "…naming the reason" "$needle" "$out"
  check "…and changes nothing" "$head" "$(git -C "$REPO" rev-parse HEAD)"
  check "$what: your repo received nothing" "$data" "$(tip "$DATA")"
  check "$what: no other repo received anything" "$other" "$(tip "$OTHER")"
}

section "a public or unknown repo receives nothing"
GITHUB_VISIBILITY=PUBLIC; export GITHUB_VISIBILITY
refused "public" "is PUBLIC"
export GITHUB_VISIBILITY=""
refused "unknown" "empty visibility"
unset GITHUB_VISIBILITY
reset_remote

section "a separate push address is the one that is checked"
git -C "$REPO" config remote.origin.pushurl "$OTHER"
refused "pushurl to another place" "not a github.com repository address"
check_contains "doctor reads the push address too" "a push would stop" "$(run doctor)"
reset_remote
git -C "$REPO" config remote.origin.pushurl git@github.com:test/other.git
: > "$STUB_LOG"; edit; run save --all --auto >/dev/null
check "GitHub is asked about the push address" "1" "$(grep -c 'repo view github.com/test/other ' "$STUB_LOG" || true)"
check "…and not about the fetch address" "0" "$(grep -c 'repo view github.com/test/data ' "$STUB_LOG" || true)"
check "…which receives the push" "$(git -C "$REPO" rev-parse HEAD)" "$(tip "$OTHER")"
reset_remote

section "two push addresses are refused"
git -C "$REPO" config --add remote.origin.pushurl "$ORIGIN"
git -C "$REPO" config --add remote.origin.pushurl git@github.com:test/other.git
refused "two addresses" "more than one address"
reset_remote

section "git's rewrite rules cannot move a push"
git -C "$REPO" config "url.$OTHER.pushInsteadOf" "$ORIGIN"
refused "pushInsteadOf" "not a github.com repository address"
reset_remote
# Two rules in a row: the address that git reports is a good one, and a second
# rule rewrites it when it is used again.
git -C "$REPO" remote set-url origin work:data.git
git -C "$REPO" config "url.git@github.com:test/.insteadOf" "work:"
git -C "$REPO" config "url.$OTHER.insteadOf" "$ORIGIN"
refused "a second rewrite" "sends"
reset_remote

section "another default remote does not catch a push"
git -C "$REPO" remote add elsewhere "$OTHER"
git -C "$REPO" config remote.pushDefault elsewhere
git -C "$REPO" config branch.main.pushRemote elsewhere
other="$(tip "$OTHER")"
shape >/dev/null
edit; run save --all --auto >/dev/null
check "your repo receives the push" "$(git -C "$REPO" rev-parse HEAD)" "$(tip "$DATA")"
check "…and the default remote does not" "$other" "$(tip "$OTHER")"
reset_remote

section "only exact github.com addresses are read"
# shellcheck source=/dev/null
slug() { bash -c 'source "$1"; repo_github_slug "$2" || echo refused' _ "$HERE/../bin/lib/repo.sh" "$1"; }
for url in https://github.com/me/data https://github.com/me/data.git https://github.com/me/data/ \
           https://token@github.com/me/data.git git@github.com:me/data.git git@github.com:me/data \
           ssh://git@github.com/me/data.git ssh://git@ssh.github.com:443/me/data.git; do
  check "reads $url" "me/data" "$(slug "$url")"
done
for url in https://github.com.example.com/me/data https://example.com/github.com/me/data \
           'https://example.com?@github.com/me/data' 'https://example.com#@github.com/me/data' \
           https://github.com/me/data/extra https://github.com/me https://github.com/me/.. \
           http://github.com/me/data git@example.com:me/data.git github.com:me/data.git \
           git@github.com.example.com:me/data /srv/data.git file:///srv/data.git \
           $'https://github.com/me/data\nhttps://example.com/x'; do
  check "refuses ${url//$'\n'/ and }" "refused" "$(slug "$url")"
done

section "a token in the address is not printed"
git -C "$REPO" remote set-url origin https://someone:hidden-token@example.com/data.git
edit; out="$(run save --all --auto; run push; run doctor)"
check_contains "the address is named" "https://example.com/data.git" "$out"
check "…without the token" "0" "$(grep -c 'hidden-token' <<<"$out" || true)"
reset_remote

section "one place runs git push"
check "no other line of the plugin runs it" "bin/lib/repo.sh:1" \
  "$(cd "$HERE/.." && grep -HnE '(^|[^a-z_-])git( -C "[^"]*"| "\$\{[a-z_]+\[@\]\}"| -c [^ ]+)* push( |$)' bin/replicant bin/*.sh bin/lib/*.sh |
    grep -vE '^[^:]+:[0-9]+: *#' | cut -d: -f1 | uniq -c | awk '{print $2 ":" $1}' | paste -sd' ')"

summary
