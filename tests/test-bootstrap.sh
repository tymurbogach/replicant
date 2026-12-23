#!/bin/bash
# G2: fresh initialization and private repository safety. Every case runs
# against a fake $HOME and a throwaway $OMARCHY_REPLICANT_HOME, with a stubbed
# gh that never reaches the network. A failed bootstrap must leave no partial
# repository and no staging directory behind.
set -uo pipefail

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CORE="$HERE/../bin/replicant-core.sh"
# shellcheck source=tests/lib.sh
source "$HERE/lib.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export OMARCHY_REPLICANT_HOME="$TMP/replicant"
mkdir -p "$HOME"

# shellcheck source=/dev/null
source "$CORE" 2>/dev/null
set +e +u

# make_gh <dir> <mode>: a stub gh that answers user lookup, repo view and repo
# create from files, never from the network. Mode selects the remote state:
#   missing  — repo view fails, create succeeds as private
#   private  — repo view succeeds with PRIVATE visibility
#   public   — repo view succeeds with PUBLIC visibility
#   createfail — repo view fails and create fails
#   empty / malformed / failvis — existing remote with empty, unexpected,
#     or failing visibility (must be rejected without local mutation)
#   newempty / newmalformed / newfail — missing remote whose post-create
#     visibility check returns empty, unexpected, or failing (must be
#     rejected without activation, retry with private succeeds)
make_gh() {
  local dir="$1" mode="$2"
  mkdir -p "$dir"
  cat > "$dir/gh" <<EOF
#!/bin/sh
echo "gh \$*" >> "$STUB_LOG"
created="$dir/created"
case "\$*" in
  *".login"*) echo "testuser"; exit 0 ;;
  *"repo view"*"visibility"*)
    case "$mode" in
      private) echo "PRIVATE"; exit 0 ;;
      public) echo "PUBLIC"; exit 0 ;;
      empty) echo ""; exit 0 ;;
      malformed) echo "weird"; exit 0 ;;
      failvis) echo "stub: visibility lookup failed" >&2; exit 1 ;;
      newempty) [ -f "\$created" ] && { echo ""; exit 0; }; exit 1 ;;
      newmalformed) [ -f "\$created" ] && { echo "weird"; exit 0; }; exit 1 ;;
      newfail) [ -f "\$created" ] && { echo "stub: visibility lookup failed" >&2; exit 1; }; exit 1 ;;
      *) [ -f "\$created" ] && { echo "PRIVATE"; exit 0; }; exit 1 ;;
    esac ;;
  *"repo view"*)
    case "$mode" in
      private|public|empty|malformed|failvis) exit 0 ;;
      newempty|newmalformed|newfail) [ -f "\$created" ] && exit 0; exit 1 ;;
      *) [ -f "\$created" ] && exit 0; exit 1 ;;
    esac ;;
  *"repo create"*)
    case "$mode" in
      createfail) echo "stub: gh create failed" >&2; exit 1 ;;
      *) touch "\$created"; exit 0 ;;
    esac ;;
  *) exit 1 ;;
esac
EOF
  chmod +x "$dir/gh"
}

no_staging_left() {
  # No init/clone staging directory may survive next to the repo or state dir.
  local left
  left=$(find "$OMARCHY_REPLICANT_HOME" "$(dirname -- "$REPO_DIR")" -maxdepth 1 \
    \( -name '.replicant-init-*' -o -name '.replicant-clone-*' \) 2>/dev/null || true)
  [[ -z "$left" ]]
}

section "missing and schema-less repositories are distinguished"
check "a directory without git is missing" "missing" "$(repo_state)"
git init -q -b main "$REPO_DIR" 2>/dev/null
check "a git repo without a schema marker is invalid" "invalid" "$(repo_state)"
rm -rf -- "$REPO_DIR"

section "init without existing state builds atomically"
export OMARCHY_REPLICANT_HOME="$TMP/replicant"
# shellcheck source=/dev/null
source "$CORE" 2>/dev/null
set +e +u
rc=0; ( set -u; core_init ) || rc=$?
check "init succeeds on a missing repo" "0" "$rc"
check "the schema marker is exact" '{"format":"replicant"}' \
  "$(cat "$REPO_DIR/.replicant/schema.json" 2>/dev/null)"
check "the entries record starts empty" "{}" \
  "$(jq -c . "$REPO_DIR/.replicant/entries.json" 2>/dev/null)"
check_true "…with one initial commit" git -C "$REPO_DIR" rev-parse HEAD
check_true "…and no staging directory left behind" no_staging_left

section "failed initialization leaves no partial repository"
rm -rf -- "$REPO_DIR"
out=$(REPLICANT_FAIL_BOOTSTRAP_AT=validate core_init 2>&1); rc=$?
check "injected failure before validation fails" "1" "$(if (( rc != 0 )); then echo 1; else echo 0; fi)"
check_contains "…naming the stage" "validate" "$out"
check_false "…leaving no repo directory" test -e "$REPO_DIR"
check_true "…and no staging directory" no_staging_left
out=$(REPLICANT_FAIL_BOOTSTRAP_AT=activate core_init 2>&1); rc=$?
check "injected failure before activation fails" "1" "$(if (( rc != 0 )); then echo 1; else echo 0; fi)"
check_false "…leaving no repo directory" test -e "$REPO_DIR"
check_true "…and no staging directory" no_staging_left

section "create without existing state stays private"
rm -rf -- "$REPO_DIR"
make_gh "$TMP/gh-missing" missing
out=$(PATH="$TMP/gh-missing:$PATH" repo_create "testrepo" 0 https 2>&1); rc=$?
check "create succeeds against a missing remote" "0" "$rc"
check "the created repo carries the exact marker" '{"format":"replicant"}' \
  "$(cat "$REPO_DIR/.replicant/schema.json" 2>/dev/null)"
check "…pointing at the private https remote" \
  "https://github.com/testuser/testrepo.git" \
  "$(git -C "$REPO_DIR" remote get-url origin 2>/dev/null)"
check_contains "…saying it is private" "private" "$out"
check_true "…and no staging directory left behind" no_staging_left

section "create against an existing private remote reuses it"
make_gh "$TMP/gh-private" private
out=$(PATH="$TMP/gh-private:$PATH" repo_create "testrepo" 0 https 2>&1); rc=$?
check "create succeeds against a private remote" "0" "$rc"
check "…keeping the same origin" \
  "https://github.com/testuser/testrepo.git" \
  "$(git -C "$REPO_DIR" remote get-url origin 2>/dev/null)"
check_true "…and no staging directory left behind" no_staging_left

section "create rejects an existing public remote before mutation"
make_gh "$TMP/gh-public" public
remote_before=$(git -C "$REPO_DIR" remote get-url origin 2>/dev/null || true)
head_before=$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || true)
tree_before=$(hash_tree "$REPO_DIR")
out=$(PATH="$TMP/gh-public:$PATH" repo_create "testrepo" 0 https 2>&1); rc=$?
check "create fails against a public remote" "1" "$(if (( rc != 0 )); then echo 1; else echo 0; fi)"
check_contains "…naming the public repo" "PUBLIC" "$out"
check_contains "…never changing visibility automatically" "private" "$out"
check "…leaving the remote untouched" "$remote_before" \
  "$(git -C "$REPO_DIR" remote get-url origin 2>/dev/null || true)"
check "…leaving HEAD untouched" "$head_before" \
  "$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || true)"
check "…leaving the tree untouched" "$tree_before" "$(hash_tree "$REPO_DIR")"
if grep -q "push" "$STUB_LOG" 2>/dev/null; then
  t_bad "…performing no push (a push was logged)"
else
  t_ok "…performing no push"
fi
check_false "…never calling repo edit for visibility" \
  grep -q "repo edit" "$STUB_LOG"

section "create rejects unknown visibility without local mutation"
for _mode in empty malformed failvis; do
  make_gh "$TMP/gh-$_mode" "$_mode"
  : > "$STUB_LOG"
  remote_before=$(git -C "$REPO_DIR" remote get-url origin 2>/dev/null || true)
  head_before=$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || true)
  tree_before=$(hash_tree "$REPO_DIR")
  out=$(PATH="$TMP/gh-$_mode:$PATH" repo_create "testrepo" 0 https 2>&1); rc=$?
  check "create fails with $_mode visibility" "1" "$(if (( rc != 0 )); then echo 1; else echo 0; fi)"
  check_contains "…leaving an actionable $_mode message" "nothing was changed locally" "$out"
  check "…leaving the remote untouched ($_mode)" "$remote_before" \
    "$(git -C "$REPO_DIR" remote get-url origin 2>/dev/null || true)"
  check "…leaving HEAD untouched ($_mode)" "$head_before" \
    "$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null || true)"
  check "…leaving the tree untouched ($_mode)" "$tree_before" "$(hash_tree "$REPO_DIR")"
  if grep -q "push" "$STUB_LOG" 2>/dev/null; then
    t_bad "…performing no push with $_mode visibility (a push was logged)"
  else
    t_ok "…performing no push with $_mode visibility"
  fi
done
unset _mode
check_false "…never calling repo edit for visibility" \
  grep -q "repo edit" "$STUB_LOG"

section "create verifies a new remote before activation"
for _mode in newempty newmalformed newfail; do
  rm -rf -- "$REPO_DIR"
  make_gh "$TMP/gh-$_mode" "$_mode"
  : > "$STUB_LOG"
  out=$(PATH="$TMP/gh-$_mode:$PATH" repo_create "newrepo" 0 https 2>&1); rc=$?
  check "a new repo with $_mode visibility fails" "1" "$(if (( rc != 0 )); then echo 1; else echo 0; fi)"
  check_contains "…with an actionable $_mode message" "nothing was changed locally" "$out"
  check_false "…leaving no repo directory ($_mode)" test -e "$REPO_DIR"
  check_true "…and no staging directory ($_mode)" no_staging_left
  if grep -q "push" "$STUB_LOG" 2>/dev/null; then
    t_bad "…performing no push with $_mode visibility (a push was logged)"
  else
    t_ok "…performing no push with $_mode visibility"
  fi
done
unset _mode

section "a transient visibility failure retries as private"
rm -rf -- "$REPO_DIR"
make_gh "$TMP/gh-retry-fail" newfail
out=$(PATH="$TMP/gh-retry-fail:$PATH" repo_create "retryrepo" 0 https 2>&1); rc=$?
check "the first attempt with failing visibility fails" "1" "$(if (( rc != 0 )); then echo 1; else echo 0; fi)"
check_false "…leaving no repo directory before retry" test -e "$REPO_DIR"
make_gh "$TMP/gh-retry-private" private
# Simulate the retry after the remote now exists as private: the created
# marker from the failed attempt is not reused across stubs, so seed the
# private stub as an existing remote instead.
touch "$TMP/gh-retry-private/created"
out=$(PATH="$TMP/gh-retry-private:$PATH" repo_create "retryrepo" 0 https 2>&1); rc=$?
check "retry with verified PRIVATE succeeds" "0" "$rc"
check "…activating the verified repo" '{"format":"replicant"}' \
  "$(cat "$REPO_DIR/.replicant/schema.json" 2>/dev/null)"
check_true "…and no staging directory left behind" no_staging_left

section "create reports recovery commands after remote failures"
rm -rf -- "$REPO_DIR"
make_gh "$TMP/gh-createfail" createfail
out=$(PATH="$TMP/gh-createfail:$PATH" repo_create "testrepo" 0 https 2>&1); rc=$?
check "a failed gh create fails" "1" "$(if (( rc != 0 )); then echo 1; else echo 0; fi)"
check_contains "…with a recovery command" "gh auth login" "$out"
check_false "…leaving no repo directory" test -e "$REPO_DIR"
check_true "…and no staging directory" no_staging_left

section "a held first push keeps the local commit"
make_gh "$TMP/gh-push" missing
rm -rf -- "$REPO_DIR"
out=$(PATH="$TMP/gh-push:$PATH" REPLICANT_FAIL_BOOTSTRAP_AT=push repo_create "pushrepo" 1 https 2>&1); rc=$?
check "an injected failure before the first push fails" "1" "$(if (( rc != 0 )); then echo 1; else echo 0; fi)"
check_contains "…keeping the retry command" "push" "$out"
check_true "…keeping the local commit" git -C "$REPO_DIR" rev-parse HEAD
check_true "…and no staging directory left behind" no_staging_left

section "clone activates a repository atomically"
v3src="$TMP/v3src"
git init -q -b main "$v3src" 2>/dev/null
git -C "$v3src" config user.name Tests 2>/dev/null
git -C "$v3src" config user.email tests@example.com 2>/dev/null
mkdir -p "$v3src/.replicant/machines" "$v3src/vault/blobs"
printf '{"format":"replicant"}\n' > "$v3src/.replicant/schema.json"
printf '{}\n' > "$v3src/.replicant/entries.json"
: > "$v3src/vault/blobs/.keep"
: > "$v3src/.replicant/machines/.keep"
git -C "$v3src" add -A 2>/dev/null
git -C "$v3src" commit -qm ready 2>/dev/null
rm -rf -- "$REPO_DIR"
out=$(repo_clone "$v3src" 2>&1); rc=$?
check "clone of a ready repo succeeds" "0" "$(if (( rc != 0 )); then echo 1; else echo 0; fi)"
check "…activating it as ready" "ready" "$(repo_state)"
check "…with the schema marker intact" '{"format":"replicant"}' \
  "$(cat "$REPO_DIR/.replicant/schema.json" 2>/dev/null)"
check "…with the same head" \
  "$(git -C "$v3src" rev-parse HEAD 2>/dev/null)" \
  "$(git -C "$REPO_DIR" rev-parse HEAD 2>/dev/null)"
check_true "…and no staging directory left behind" no_staging_left

section "failed clone leaves no partial repository"
rm -rf -- "$REPO_DIR"
out=$(REPLICANT_FAIL_BOOTSTRAP_AT=validate repo_clone "$v3src" 2>&1); rc=$?
check "injected failure before clone validation fails" "1" "$(if (( rc != 0 )); then echo 1; else echo 0; fi)"
check_false "…leaving no repo directory" test -e "$REPO_DIR"
check_true "…and no staging directory" no_staging_left
rm -rf -- "$REPO_DIR"
out=$(repo_clone "/nonexistent/remote-$RANDOM.git" 2>&1); rc=$?
check "clone of an unreachable remote fails" "1" "$(if (( rc != 0 )); then echo 1; else echo 0; fi)"
check_contains "…with a recovery command" "clone" "$out"
check_false "…leaving no repo directory" test -e "$REPO_DIR"
check_true "…and no staging directory" no_staging_left

section "hooks inside a backup never run"
# A backup is data that another machine wrote. Each hook here leaves a mark if
# Git runs it. The list covers clone, pull, worktree, commit, merge and push.
hooksrc="$TMP/hooksrc"; ran="$TMP/hooks-ran"; : > "$ran"
cp -a "$v3src" "$hooksrc"
mkdir -p "$hooksrc/.githooks"
for h in pre-commit prepare-commit-msg commit-msg post-commit post-checkout post-merge \
         pre-merge-commit pre-rebase post-rewrite post-index-change reference-transaction pre-push; do
  printf '#!/bin/sh\necho %s >> "%s"\n' "$h" "$ran" > "$hooksrc/.githooks/$h"
  chmod +x "$hooksrc/.githooks/$h"
done
git -C "$hooksrc" add -A 2>/dev/null
git -C "$hooksrc" commit -qm hooks 2>/dev/null
# exercise_repo: one pull, one linked worktree and one commit in the data repo.
exercise_repo() {
  git -C "$hooksrc" commit -q --allow-empty -m next 2>/dev/null
  bash -c 'source "$1"; repo_pull' _ "$CORE" >/dev/null 2>&1
  bash -c 'source "$1"; git -C "$REPO_DIR" worktree add --detach -- "$2" HEAD &&
    git -C "$REPO_DIR" worktree remove --force -- "$2"' _ "$CORE" "$TMP/hook-wt" >/dev/null 2>&1
  printf '%s\n' "$1" > "$REPO_DIR/$1"
  bash -c 'source "$1"; git -C "$REPO_DIR" add -A && git -C "$REPO_DIR" -c user.name=T -c user.email=t@example.com commit -qm "$2"' \
    _ "$CORE" "$1" >/dev/null 2>&1
}
rm -rf -- "$REPO_DIR"
# A relative hooks path in the user's own Git settings reaches into the clone.
git config --global core.hooksPath .githooks
out=$(repo_clone "$hooksrc" 2>&1); rc=$?
git config --global --unset core.hooksPath
check "a backup that carries hooks still clones" "0" "$rc"
check "…and the clone runs none of them" "" "$(sort -u "$ran")"
check "…and Git uses the hooks of the plugin" "$(cd "$HERE/.." && pwd)/bin/hooks" "$(repo_hooks_path)"
exercise_repo after-clone
check "a pull, a worktree and a commit run none of them" "" "$(sort -u "$ran")"
check "…and the commit landed" "after-clone" "$(git -C "$REPO_DIR" log -1 --format=%s)"
# Releases up to 0.44.2 pointed Git at the hooks in the backup.
: > "$ran"
git -C "$REPO_DIR" config core.hooksPath .githooks
exercise_repo after-update
check "a repo from an older release stops running them" "" "$(sort -u "$ran")"
check "…and the commit landed too" "after-update" "$(git -C "$REPO_DIR" log -1 --format=%s)"
P_GH="gh""p_"
printf 'token = %sabcdefghijklmnopqrstuvwxyz0123456789\n' "$P_GH" > "$REPO_DIR/leak.conf"
git -C "$REPO_DIR" add leak.conf
check_false "the hook of the plugin still blocks a token" \
  git -C "$REPO_DIR" -c user.name=T -c user.email=t@example.com commit -qm leak
check "a new repo gets no hook file of its own" "" \
  "$(rm -rf -- "$REPO_DIR"; core_init >/dev/null 2>&1; git -C "$REPO_DIR" ls-files .githooks; ls -d "$REPO_DIR/.githooks" 2>/dev/null)"
check "…and uses the hooks of the plugin" "$(cd "$HERE/.." && pwd)/bin/hooks" "$(repo_hooks_path)"
# Git settings that cannot be written leave the hooks path as it was. Nothing
# may run in that repo until it is corrected.
git -C "$REPO_DIR" config core.hooksPath .githooks
: > "$REPO_DIR/.git/config.lock"
check_false "a hooks path that cannot be corrected stops the command" \
  bash -c 'source "$1"' _ "$CORE"
rm -f -- "$REPO_DIR/.git/config.lock"

section "clone refuses an incomplete vault"
incomplete="$TMP/v3incomplete"
git init -q -b main "$incomplete" 2>/dev/null
git -C "$incomplete" config user.name Tests 2>/dev/null
git -C "$incomplete" config user.email tests@example.com 2>/dev/null
mkdir -p "$incomplete/.replicant/machines" "$incomplete/vault/blobs"
printf '{"format":"replicant"}\n' > "$incomplete/.replicant/schema.json"
printf '{}\n' > "$incomplete/.replicant/entries.json"
printf 'ciphertext\n' > "$incomplete/vault/blobs/0123456789abcdef0123456789abcdef.age"
: > "$incomplete/.replicant/machines/.keep"
git -C "$incomplete" add -A 2>/dev/null
git -C "$incomplete" commit -qm incomplete 2>/dev/null
rm -rf -- "$REPO_DIR"
out=$(repo_clone "$incomplete" 2>&1); rc=$?
check "a staged clone with blobs but no index fails" "1" "$(if (( rc != 0 )); then echo 1; else echo 0; fi)"
check_contains "…naming the missing vault file" "vault/index.age" "$out"
check_false "…leaving no repo directory" test -e "$REPO_DIR"
check_true "…and no staging directory" no_staging_left

summary
