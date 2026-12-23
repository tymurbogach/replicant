# shellcheck shell=bash disable=SC2034
# briefcache.sh: a local cache for the brief-status counts.
# Sourced by replicant-core.sh, which sets the paths it uses. It defines
# functions and data and runs nothing. Other modules read its data.
#
# The bar polls `status --json --brief` once a minute, and every poll ran the
# full content comparison (one cmp per file, one decrypt per secret). The full
# payload stays authoritative and never reads this cache. The brief payload
# reuses the last counts when nothing observable moved.
#
# What the cache holds: the previous counts, the live paths they came from, and
# one fingerprint. The fingerprint is a hash over the inputs of the registry
# (repo HEAD, profile, tracked lists), the file metadata of the repo copies, the
# keys and the incoming list, and the file metadata of every live path. It never
# holds file contents, secret values or plaintext hashes.
#
# A hit never builds the registry, because that decrypts the vault. Everything
# the registry reads is part of the fingerprint instead.
#
# Limit: the fingerprint is metadata, not content. It includes the change time,
# which no ordinary tool can set back. Full status compares bytes on every call.

BRIEFCACHE_VERSION=3

# briefcache_file: the cache path. Machine-local on purpose, like incoming.
briefcache_file() {
  printf '%s\n' "$REPLICANT_HOME/cache/state.json"
}

# briefcache_invalidate: drop the cache. Never fails, so callers under
# `set -e` need no guard. Every writer calls this; the HEAD, profile,
# incoming and key guards below catch anything a writer missed.
briefcache_invalidate() {
  local cache
  cache=$(briefcache_file)
  rm -f -- "$cache" 2>/dev/null || true
  return 0
}

# briefcache_fingerprint [live path...]: one hash of everything the counts
# depend on. find gets every path in one call: -H follows a tracked symlink the
# way the comparison does, a directory lists its files, and a path that is not
# there prints nothing, so a file that appears or goes changes the hash.
briefcache_fingerprint() {
  local meta='%s %i %T@ %C@ %p\n'
  {
    git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || echo nogit
    current_profile 2>/dev/null || echo noprofile
    printf '%s\n' "$MACHINE" ${MANIFEST[@]+"${MANIFEST[@]}"} ${SECRETS_MANIFEST[@]+"${SECRETS_MANIFEST[@]}"} \
      ${USER_MANIFEST[@]+"${USER_MANIFEST[@]}"} ${USER_SECRETS[@]+"${USER_SECRETS[@]}"} \
      ${AUTO_MANIFEST[@]+"${AUTO_MANIFEST[@]}"}
    {
      find "$REPO_DIR" -path "$REPO_DIR/.git" -prune -o -type f -printf "$meta" 2>/dev/null
      find -H "$INCOMING_FILE" "$REPLICANT_HOME/keys" "$@" -type f -printf "$meta" 2>/dev/null || true
    } | LC_ALL=C sort
  } | sha256sum | cut -d' ' -f1
}

# briefcache_write <began> <unsaved> <incoming> <locked> <missing> <needs_action>:
# store the counts with their fingerprint. A file that changed after <began>
# may have changed after it was counted, so the counts are not stored and the
# next poll evaluates again. Best effort: a failure never fails the status call.
briefcache_write() {
  local began="$1"; shift
  local counts="$*" cache cachedir tmp row print
  local -a watch=()
  cache=$(briefcache_file)
  cachedir=$(dirname -- "$cache")
  mkdir -p -- "$cachedir" 2>/dev/null || return 0
  registry_build 2>/dev/null || return 0
  for row in ${REGISTRY[@]+"${REGISTRY[@]}"}; do
    # The live path is the sixth field. Tabs become \x1f first, because read
    # collapses a run of tabs and an empty field would shift the rest.
    IFS=$'\x1f' read -r _ _ _ _ _ row _ <<<"${row//$'\t'/$'\x1f'}"
    [[ -n "$row" ]] && watch+=("${row%/}")
  done
  [[ -z "$(find -H ${watch[@]+"${watch[@]}"} -newerct "@$began" -print -quit 2>/dev/null)" ]] || return 0
  print=$(briefcache_fingerprint ${watch[@]+"${watch[@]}"}) || return 0
  tmp=$(mktemp -- "$cachedir/.state.XXXXXX") || return 0
  if jq -nc --argjson version "$BRIEFCACHE_VERSION" --arg print "$print" --arg counts "$counts" \
       '{version: $version, fingerprint: $print, counts: $counts, watch: $ARGS.positional}' \
       --args ${watch[@]+"${watch[@]}"} > "$tmp" 2>/dev/null &&
     mv -f -- "$tmp" "$cache" 2>/dev/null; then
    return 0
  fi
  rm -f -- "$tmp" 2>/dev/null || true
  return 0
}

# briefcache_read: print "<unsaved> <incoming> <locked> <missing> <needs_action>"
# from the cache when the fingerprint still matches. Return 1 on any miss, so
# the caller falls back to the authoritative evaluation. Prints nothing on miss.
briefcache_read() {
  local cache
  local -a c=()
  cache=$(briefcache_file)
  [[ -f "$cache" ]] || return 1
  mapfile -t c < <(jq -r --argjson version "$BRIEFCACHE_VERSION" \
    'select(.version == $version) | .fingerprint, .counts, .watch[]' -- "$cache" 2>/dev/null)
  [[ "${c[1]:-}" =~ ^[0-9]+\ [0-9]+\ [0-9]+\ [0-9]+\ (true|false)$ ]] || return 1
  [[ "$(briefcache_fingerprint "${c[@]:2}")" == "${c[0]}" ]] || return 1
  printf '%s\n' "${c[1]}"
  return 0
}
