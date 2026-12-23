# shellcheck shell=bash
# repo.sh: Git repository lifecycle and remote transport.
# Sourced by replicant-core.sh. Functions return status and write diagnostics;
# the CLI owns command parsing, confirmation, and presentation.

# bootstrap_fail_at <stage>: fail when REPLICANT_FAIL_BOOTSTRAP_AT names this
# stage (validate, activate, or push). Tests inject a failure at every
# bootstrap boundary through it, proving that no partial repo survives.
bootstrap_fail_at() {
  [[ "${REPLICANT_FAIL_BOOTSTRAP_AT:-}" == "$1" ]] || return 0
  printf 'bootstrap: injected failure before %s\n' "$1" >&2
  return 1
}

# Repository-shape writes (scope, policy, track, keys, create) commit through
# the transaction engine in bin/lib/transaction.sh: journal first, one commit
# of exactly the staged paths, push after activation. Nothing here commits
# directly, so no git failure can pass silently. A create whose push fails
# keeps its local commit with the journal: `tx resume` retries the push and
# `doctor` names it, instead of leaving a commit no tool knows about.

# repo_remote_url: the origin URL, or nothing. Read-only helper so the CLI
# never shells out to git itself.
repo_remote_url() { git -C "$REPO_DIR" remote get-url origin 2>/dev/null || true; }

# repo_hooks_path: the repo's core.hooksPath, or nothing. Read-only helper
# so the CLI never shells out to git itself.
repo_hooks_path() { git -C "$REPO_DIR" config core.hooksPath 2>/dev/null || true; }

# repo_trust_hooks <git-dir>: make Git use the hooks of the plugin in the data
# repo. A backup is data that another machine wrote, so a hook inside it must
# never run. Releases up to 0.44.2 pointed Git at the .githooks directory of the
# backup, so the core calls this before anything else touches the repo. The
# loop is for two commands that correct the same repo at the same time.
repo_trust_hooks() {
  local dir="$1" try
  [[ -e "$dir/.git" ]] || return 0
  for try in 1 2 3; do
    [[ "$(git -C "$dir" config core.hooksPath 2>/dev/null)" == "$HOOKS_DIR" ]] && return 0
    git -C "$dir" config --replace-all core.hooksPath "$HOOKS_DIR" 2>/dev/null || sleep "0.$try"
  done
  [[ "$(git -C "$dir" config core.hooksPath 2>/dev/null)" == "$HOOKS_DIR" ]] && return 0
  echo "stopped: could not turn off the Git hooks inside the backup at $dir" >&2
  printf 'set them by hand, then retry: %s\n' "$(shell_words git -C "$dir" config --replace-all core.hooksPath "$HOOKS_DIR")" >&2
  return 1
}

# repo_github_slug <url>: the owner/name of a github.com address, or failure.
# The forms are exact on purpose. An address that this function cannot read is
# an address whose visibility nobody checked.
repo_github_slug() {
  local rest=""
  if [[ "$1" =~ ^https://([A-Za-z0-9._~%:-]+@)?github\.com/(.+)$ ]]; then
    rest="${BASH_REMATCH[2]}"
  elif [[ "$1" =~ ^git@github\.com:/?(.+)$ ]]; then
    rest="${BASH_REMATCH[1]}"
  elif [[ "$1" =~ ^ssh://git@(github\.com(:22)?|ssh\.github\.com:443)/(.+)$ ]]; then
    rest="${BASH_REMATCH[3]}"
  fi
  rest="${rest%/}"; rest="${rest%.git}"
  [[ "$rest" =~ ^[A-Za-z0-9_-]+/[A-Za-z0-9._-]+$ ]] || return 1
  [[ "${rest#*/}" != "." && "${rest#*/}" != ".." ]] || return 1
  printf '%s\n' "$rest"
}

# repo_url_public <url>: the address without a user name or token, for output.
repo_url_public() { printf '%s\n' "$1" | sed -E 's#^(https?://)[^/@]*@#\1#'; }

# repo_push_target <git-dir>: where a push to origin really goes. Git can push
# to another address than the one it fetches from (pushurl, pushInsteadOf), and
# to several at once, so this asks for the push addresses and requires exactly
# one on github.com. Sets REPO_PUSH_URL and REPO_PUSH_SLUG.
repo_push_target() {
  local dir="$1" urls
  REPO_PUSH_URL=""; REPO_PUSH_SLUG=""
  urls=$(git -C "$dir" remote get-url --push --all origin 2>/dev/null) || urls=""
  if [[ -z "$urls" ]]; then
    echo "not pushed: origin has no push address" >&2
    return 1
  fi
  if [[ "$urls" == *$'\n'* ]]; then
    echo "not pushed: origin pushes to more than one address, and a backup goes to one private repo" >&2
    echo "keep one: git -C $REPO_DIR config --unset-all remote.origin.pushurl" >&2
    return 1
  fi
  if ! REPO_PUSH_SLUG=$(repo_github_slug "$urls"); then
    REPO_PUSH_SLUG=""
    echo "not pushed: $(repo_url_public "$urls") is not a github.com repository address, so nothing can confirm that it is private" >&2
    echo "point origin at your private repo: git -C $REPO_DIR remote set-url origin https://github.com/<you>/<repo>.git" >&2
    return 1
  fi
  REPO_PUSH_URL="$urls"
}

# repo_push_verified <git-dir> <git push arguments...>: the only place that
# runs git push. It confirms that the push address is a private repo, then
# pins the push to that address, so what was verified is what receives the
# backup. An insteadOf rule can still rewrite a pinned address, so the pinned
# one is read back first. The remote keeps its name, because the tracking
# branch must move: the ahead count and the journals read it.
repo_push_verified() {
  local dir="$1" pinned
  shift
  repo_push_target "$dir" || return 1
  if ! repo_verify_private "$REPO_PUSH_SLUG"; then
    echo "not pushed: github.com/$REPO_PUSH_SLUG is not confirmed as private" >&2
    return 1
  fi
  local -a pin=(-c "remote.origin.pushurl=" -c "remote.origin.pushurl=$REPO_PUSH_URL")
  pinned=$(git -C "$dir" "${pin[@]}" remote get-url --push --all origin 2>/dev/null) || pinned=""
  if [[ "$(repo_github_slug "$pinned")" != "$REPO_PUSH_SLUG" ]]; then
    echo "not pushed: a git rule sends $(repo_url_public "$REPO_PUSH_URL") to another address" >&2
    echo "look for it: git -C $REPO_DIR config --show-origin --get-regexp '^url\\.'" >&2
    return 1
  fi
  git -C "$dir" "${pin[@]}" push "$@"
}

# repo_push_hint <push error>: the way out of a failed push. A refused address
# and a rejected push need different steps.
repo_push_hint() {
  if [[ "$1" == *"not pushed: "* ]]; then
    echo "The commit is safe on this machine. Fix the cause above, then run 'replicant push'."
  else
    echo "Another machine may have saved first. Run 'replicant pull', then push again."
  fi
}

# repo_verify_private <slug>: require explicit PRIVATE visibility. Fails
# closed on any unknown result: command failure, empty output, or a
# non-PRIVATE value. Prints an actionable message and changes nothing
# locally. Authentication and network failures stay distinct from a PUBLIC
# repository so the user knows whether to log in or flip visibility. The host
# is part of the question, so GH_HOST cannot answer for another server.
repo_verify_private() {
  local slug="$1" vis_raw vis
  if ! vis_raw=$(timeout 15 gh repo view "github.com/$slug" --json visibility --jq .visibility 2>/dev/null); then
    echo "could not verify github.com/$slug is private — 'gh repo view $slug --json visibility' failed; run 'gh auth login', check the network, then retry" >&2
    return 1
  fi
  vis=$(printf '%s' "$vis_raw" | tr -d '[:space:]')
  if [[ -z "$vis" ]]; then
    echo "could not verify github.com/$slug is private — GitHub returned an empty visibility; run 'gh auth login', check the network, then retry" >&2
    return 1
  fi
  if [[ "$vis" == PRIVATE ]]; then
    return 0
  fi
  if [[ "$vis" == PUBLIC ]]; then
    echo "repo github.com/$slug is PUBLIC — replicant holds secrets, so it never uses a public repo" >&2
    echo "switch it to private by hand (gh repo edit $slug --visibility private), then retry" >&2
    return 1
  fi
  echo "repo github.com/$slug has unexpected visibility '$vis', expected PRIVATE — switch it to private by hand (gh repo edit $slug --visibility private), then retry" >&2
  return 1
}

# private GitHub repo. Every remote preflight runs before any local mutation:
# a rejected or failed remote leaves the local repo exactly as it was. A
# PUBLIC remote is refused, never flipped: flipping it would be a visibility
# change the user never asked for. Origin is set last, after the local repo
# validates, so a failed create never leaves a re-pointed origin behind.
repo_create() {
  local name="$1" do_push="${2:-0}" transport="${3:-https}" gh_user url
  local fresh=0 txdir="" candidate="" subject=""
  [[ "$name" =~ ^[A-Za-z0-9._-]+$ && ${#name} -le 100 && "$name" != "." && "$name" != ".." ]] || { echo "invalid name: $name" >&2; return 1; }
  [[ "$transport" == https || "$transport" == ssh ]] || { echo "invalid transport: $transport" >&2; return 1; }
  gh_user=$(gh api user --jq .login 2>/dev/null || gh auth status 2>&1 | grep -oP 'account \K\w+' | head -n1)
  if [[ -z "$gh_user" ]]; then
    echo "no gh user — run 'gh auth login', then retry 'replicant create $name'" >&2
    return 1
  fi
  echo "creating github.com/$gh_user/$name --private ..." >&2
  if gh repo view "$gh_user/$name" >/dev/null 2>&1; then
    repo_verify_private "$gh_user/$name" || { echo "nothing was changed locally" >&2; return 1; }
  else
    gh repo create "$name" --private --description "Omarchy replicant private repo" >/dev/null 2>&1 || {
      echo "gh create failed — run 'gh auth login', then retry 'replicant create $name'" >&2
      return 1
    }
    repo_verify_private "$gh_user/$name" || { echo "nothing was changed locally" >&2; return 1; }
  fi
  if [[ "$transport" == ssh ]]; then
    url="git@github.com:$gh_user/$name.git"
  else
    url="https://github.com/$gh_user/$name.git"
  fi
  if [[ "$(repo_state)" == missing ]]; then
    # Staged and atomic on its own: a failed init leaves no repo behind, and
    # the journal below opens only once the repo exists to commit in.
    core_init_staged || return 1
    fresh=1
  fi
  local subject
  subject="replicant: create $name $(date -Is)"
  tx_shape_begin "create" "$subject" || return 1
  local txdir="$TX_DIR" candidate
  if ! _repo_create_relay "$fresh" "$url"; then
    tx_abort "$txdir"
    return 1
  fi
  candidate=$(tx_shape_commit "$subject" "$txdir" -- .) || return 1
  if [[ -z "$candidate" ]]; then
    # Nothing to commit: an existing repo that was already committed. A
    # requested push still pushes whatever is ahead (or nothing, quietly).
    if (( do_push )); then
      _repo_create_push "$url" "$txdir" || return 1
    else
      tx_abort "$txdir"
      echo "remote $url; run replicant save --auto to push" >&2
    fi
    return 0
  fi
  if (( do_push )); then
    _repo_create_push "$url" "$txdir" || return 1
  else
    tx_meta_field "$txdir" push "held" \
      || echo "create: warning: the push state did not reach the journal" >&2
    tx_remove "$txdir"
    briefcache_invalidate 2>/dev/null || true
    progress_result local-only "Saved on this machine, not pushed" "replicant push"
    echo "remote $url; run replicant save --auto to push" >&2
  fi
}

# _repo_create_relay <fresh: 0|1> <url>: the worktree half of a create. Copies
# the live state in (fresh repos get their layout first, the way core_init did)
# and points origin at the new remote. Commits nothing: tx_shape_commit owns
# the single commit. Fails before any commit, so the caller drops the
# pre-commit journal and the worktree stays reviewable.
_repo_create_relay() {
  local fresh="$1" url="$2" current_url
  if (( fresh )); then
    ensure_repo_layout || return 1
  fi
  core_backup || return 1
  current_url=$(git -C "$REPO_DIR" remote get-url origin 2>/dev/null || true)
  if [[ -n "$current_url" && "$current_url" != "$url" ]]; then
    echo "repository already points at $current_url — re-point it by hand ($(shell_words git -C "$REPO_DIR" remote set-url origin "$url")), then retry; nothing was changed" >&2
    return 1
  elif [[ -z "$current_url" ]]; then
    git -C "$REPO_DIR" remote add origin "$url" || return 1
  fi
  git -C "$REPO_DIR" branch -M main 2>/dev/null || true
  return 0
}

# _repo_create_push <url> <txdir>: the first push, with upstream tracking. A
# held or failed push keeps the local commit with its journal (retry: `tx
# resume <uuid>` or `push`), the way every shape transaction does. Prints the
# same recovery lines the direct push always printed.
_repo_create_push() {
  local url="$1" txdir="$2"
  if ! bootstrap_fail_at push; then
    tx_meta_field "$txdir" push "failed" \
      || echo "create: warning: the push state did not reach the journal" >&2
    echo "push to $url held by injected failure — the local commit is kept; retry 'replicant push'" >&2
    echo "The transaction is kept — resume it with 'tx resume' (see 'tx list')." >&2
    briefcache_invalidate 2>/dev/null || true
    progress_result local-only "Saved locally, but the push failed" "replicant push"
    return 1
  fi
  progress_stage publish false "Publishing"
  if repo_push_verified "$REPO_DIR" -u origin HEAD 2>&1; then
    tx_meta_field "$txdir" push "ok" \
      || echo "create: warning: the push state did not reach the journal" >&2
    tx_remove "$txdir"
    briefcache_invalidate 2>/dev/null || true
    progress_result success "Created and pushed" ""
    echo "pushed to $url (private)" >&2
    return 0
  fi
  tx_meta_field "$txdir" push "failed" \
    || echo "create: warning: the push state did not reach the journal" >&2
  echo "push to $url failed — the local commit is kept; fix the cause above, then run 'replicant push'. If another machine saved first, run 'replicant pull' before" >&2
  echo "The transaction is kept — resume it with 'tx resume' (see 'tx list')." >&2
  briefcache_invalidate 2>/dev/null || true
  progress_result local-only "Saved locally, but the push failed" "replicant push"
  return 1
}

repo_push() {
  [[ -e "$REPO_DIR/.git" ]] || { echo "no repo — clone first" >&2; return 1; }
  local remote branch ahead err
  remote=$(git -C "$REPO_DIR" remote get-url origin 2>/dev/null || true)
  if [[ -z "$remote" ]]; then
    echo "nothing to push — there is no remote yet: run 'replicant create --push'" >&2
    return 0
  fi
  branch=$(git -C "$REPO_DIR" rev-parse --abbrev-ref HEAD 2>/dev/null || echo main)
  if ! git -C "$REPO_DIR" rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1; then
    echo "→ First push of $branch to $(repo_url_public "$remote")" >&2
    if err=$(repo_push_verified "$REPO_DIR" -u origin "$branch" 2>&1); then
      echo "pushed" >&2
      tx_settle
      return 0
    fi
  else
    ahead=$(git -C "$REPO_DIR" log --oneline '@{u}..HEAD' 2>/dev/null | wc -l)
    if (( ahead == 0 )); then
      echo "nothing to push" >&2
      [[ -n $(git -C "$REPO_DIR" status --porcelain 2>/dev/null) ]] &&
        echo "  there are uncommitted changes — 'save --auto' commits and pushes them" >&2
      return 0
    fi
    echo "→ Pushing $(plural "$ahead" commit) to $(repo_url_public "$remote")" >&2
    if err=$(repo_push_verified "$REPO_DIR" origin HEAD 2>&1); then
      echo "pushed" >&2
      tx_settle
      return 0
    fi
  fi
  echo "Saved locally, but the push to GitHub failed:" >&2
  printf '%s\n' "$err" | sed 's/^/    /' >&2
  repo_push_hint "$err" >&2
  return 1
}

repo_pull() {
  [[ -e "$REPO_DIR/.git" ]] || { echo "no repo — clone first" >&2; return 1; }
  local dirt before branch after moved n
  dirt=$(git -C "$REPO_DIR" status --porcelain 2>/dev/null || true)
  if [[ -n "$dirt" ]]; then
    echo "pull: the repo has uncommitted changes — pull needs a clean worktree:" >&2
    printf '%s\n' "$dirt" | head -n 20 | sed 's/^/    /' >&2
    echo "Review them with 'changes' or 'git -C $REPO_DIR diff'." >&2
    echo "Save them with 'save --all -m \"why\"', or discard the worktree changes, then pull again." >&2
    return 1
  fi
  git -C "$REPO_DIR" fetch --all --prune >/dev/null 2>&1 ||
    echo "could not reach the remote — using what is already here" >&2
  before=$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || true)
  branch=$(git -C "$REPO_DIR" rev-parse --abbrev-ref HEAD 2>/dev/null || echo main)
  if ! git -C "$REPO_DIR" pull --rebase --quiet origin "$branch" 2>&1; then
    git -C "$REPO_DIR" rebase --abort >/dev/null 2>&1 || true
    echo "pull failed — nothing was changed; look at $REPO_DIR" >&2
    return 1
  fi
  after=$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || true)
  if [[ -z "$before" || "$before" == "$after" ]]; then
    echo "already up to date" >&2
    return 0
  fi
  moved=$(bash "$REAL_CORE" incoming "$before" "$after" 2>/dev/null)
  rm -f -- "$REPLICANT_HOME/cache/state.json" 2>/dev/null || true
  if [[ -z "$moved" ]]; then
    echo "pulled — nothing of yours changed" >&2
    return 0
  fi
  n=$(printf '%s\n' "$moved" | grep -c .)
  echo "pulled — $(plural "$n" file) changed on another machine" >&2
  printf '%s\n' "$moved" | sed 's/^/  /' >&2
  echo "  'restore --apply' brings them onto this machine; until then they show as ↓ to restore" >&2
}

# repo_clone <git-url>: clone into a temp dir beside the final path (same
# filesystem, so the rename is atomic), validate the staged clone, and move
# it is rejected before activation. Any
# failure removes the staging dir: a failed clone leaves no partial repo.
repo_clone() {
  local url="$1" parent stage
  [[ -n "$url" ]] || { echo "usage: clone <git-url>" >&2; return 2; }
  if command -v omarchy-git-url-check >/dev/null 2>&1; then
    omarchy-git-url-check "$url" || { echo "refusing to clone '$url': it does not name a repository" >&2; return 1; }
  fi
  repo_exists && { echo "$REPO_DIR already exists — pull or remove it" >&2; return 1; }
  parent="$(dirname -- "$REPO_DIR")"
  mkdir -p -- "$parent" || return 1
  stage="$(mktemp -d "$parent/.replicant-clone-XXXXXX")" || return 1
  if ! _repo_clone_build "$url" "$stage"; then
    rm -rf -- "$stage"
    return 1
  fi
  if ! bootstrap_fail_at activate; then
    rm -rf -- "$stage"
    return 1
  fi
  if ! mv -- "$stage" "$REPO_DIR"; then
    rm -rf -- "$stage"
    printf 'clone: could not activate the staged clone at %s — nothing was changed\n' "$REPO_DIR" >&2
    return 1
  fi
  rm -f -- "$REPLICANT_HOME/cache/state.json" 2>/dev/null || true
  echo "cloned into $REPO_DIR — run replicant restore --dry-run" >&2
}

# _repo_clone_build <url> <stage>: clone and validate inside the staging dir.
# Writes nothing outside the stage. Prints the exact recovery command after
# every remote failure.
_repo_clone_build() {
  local url="$1" stage="$2" branches
  if ! bootstrap_fail_at validate; then
    return 1
  fi
  # The hooks path is set before the first checkout, which can run a hook.
  git clone -c core.hooksPath="$HOOKS_DIR" -- "$url" "$stage" 2>&1 || {
    echo "clone failed — the temporary clone was removed; check access, then retry:" >&2
    echo "  gh auth login" >&2
    printf '  %s\n' "$(shell_words replicant clone "$url")" >&2
    return 1
  }
  if ! git -C "$stage" rev-parse HEAD >/dev/null 2>&1; then
    branches=$(git -C "$stage" branch -r --format='%(refname:short)' 2>/dev/null | sed 's|^origin/||' | grep -v '^HEAD' | paste -sd' ' -)
    if [[ -z "$branches" ]]; then
      echo "the clone worked but the remote is empty. Use 'replicant create --push' on the first machine." >&2
      return 1
    fi
    local branch="${branches%% *}"
    git -C "$stage" checkout -q -B "$branch" "origin/$branch" || {
      echo "clone: could not check out remote branch $branch" >&2; return 1; }
  fi
  if REPO_DIR="$stage" require_ready_schema; then
      :
  else
        printf 'clone: the staged schema marker is invalid — the temporary clone was removed; verify the remote, then retry %s\n' "$(shell_words replicant clone "$url")" >&2
        return 1
  fi
  return 0
}
