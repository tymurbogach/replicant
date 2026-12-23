# shellcheck shell=bash disable=SC2034
# layout.sh: the repo layout.
# Sourced by replicant-core.sh, which sets the paths it uses. It defines
# functions and data and runs nothing. Other modules read its data.

ensure_repo_layout() {
  # Before the first write below, and not only in the format check.
  [[ ! -e "$REPO_DIR/.git" ]] || repo_refuse_links || return 1
  mkdir -p "$CONFIG_DIR" "$STATE_DIR" "$TEMPLATES_DIR"
  # A repo with inventory flat in state/ has it moved under this machine's
  # name rather than leaving two shapes to support forever; git records the
  # move like any other change.
  # `mv -n` is not enough: it exits 0 and does NOTHING when the target already
  # exists, so a half-moved repo kept a stale flat copy of every inventory
  # file next to the scoped one, forever. The scoped copy is regenerated from
  # this machine on every backup, so where both exist it is the newer of the
  # two and the flat one is what goes.
  local flat name
  for flat in "$STATE_ROOT"/*.txt; do
    [[ -f "$flat" ]] || continue
    name=$(basename "$flat")
    if [[ -f "$STATE_DIR/$name" ]]; then
      rm -f -- "$flat"
    else
      mv -- "$flat" "$STATE_DIR/$name" 2>/dev/null || true
    fi
  done
  # format every writer after it must understand. The skeleton lands before
  # the scope and track ensures below, so those gates see the marker and a
  # metadata below.
  # -e, not -d: a save transaction works in a linked worktree, whose .git is
  # a file pointing at the main repo. Re-running init there would break it.
  if [[ ! -e "$REPO_DIR/.git" ]]; then
    git -C "$REPO_DIR" init -q -b main
    git -C "$REPO_DIR" config init.defaultBranch main 2>/dev/null || true
    # $USER is not set everywhere (a container, a systemd unit). Under set -u its
    # absence wrote an empty identity, and every commit after it failed. Ask the
    # system instead.
    local who; who=$(id -un)
    git -C "$REPO_DIR" config user.name  "${GIT_AUTHOR_NAME:-$(git config --global user.name 2>/dev/null || echo "$who")}"
    git -C "$REPO_DIR" config user.email "${GIT_AUTHOR_EMAIL:-$(git config --global user.email 2>/dev/null || echo "$who@replicant")}"
    repo_trust_hooks "$REPO_DIR" || return 1
    ensure_repository_layout
    # The tracked lists were built at source time, before this repo existed:
    # a fallback read then may have invented entries the canonical stores do
    # not hold. Rebuild them now, so the copy and prune passes below see the
    # version 3 records and never copy a file nothing tracks.
    load_user_manifest
    load_auto_manifest
    invalidate_scopes_cache
  else
    repo_trust_hooks "$REPO_DIR" || return 1
    require_ready_schema || return 1
    refresh_machine_metadata
  fi
  mkdir -p "$REPO_DIR/profiles/$(current_profile)/config" 2>/dev/null || true
  record_repo_version 2>/dev/null || true
  # .gitignore (state/ is generated, .bak.* ignored, secrets/ tracked)
  if [[ ! -f "$REPO_DIR/.gitignore" ]]; then
    cat >"$REPO_DIR/.gitignore" <<'GI'
# — replicant repo —
*.bak.*
*.bak
**/.cache/
**/Cache/
GI
  fi
}

# an empty entry registry, and this machine's metadata. It never overwrites:
# in the machine record, and secrets live in the encrypted vault index.
ensure_repository_layout() {
  local rdir="$REPO_DIR/.replicant"
  mkdir -p "$rdir/machines" "$REPO_DIR/vault/blobs"
  : > "$REPO_DIR/vault/blobs/.keep"
  if [[ ! -f "$rdir/schema.json" ]]; then
    printf '{"format":"replicant"}\n' > "$rdir/schema.json"
  fi
  [[ -f "$rdir/entries.json" ]] || printf '{}\n' > "$rdir/entries.json"
  refresh_machine_metadata
}
