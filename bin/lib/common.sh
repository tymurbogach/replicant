# shellcheck shell=bash
# common.sh: what the CLI and the core both need, defined once. Both source it.
# It holds functions only, and runs nothing when it is sourced.

# plural <n> <singular> [plural]: "1 file", "4 files". Every count this tool
# printed used to read "4 file(s)", and the parenthesis never said anything that
# the number did not.
plural() {
  local n="$1" one="$2" many="${3:-$2s}"
  if [[ "$n" == 1 ]]; then printf '%s %s\n' "$n" "$one"; else printf '%s %s\n' "$n" "$many"; fi
}

# replicant_machine: the name of this machine, as the repo records it under
# state/<machine>/. REPLICANT_MACHINE overrides it for the tests. The CLI used
# `hostname -s` for the same idea, so the two could disagree.
replicant_machine() {
  printf '%s\n' "${REPLICANT_MACHINE:-$(hostnamectl --static 2>/dev/null || hostname 2>/dev/null || echo unknown)}"
}

# What a saved inventory may name. The repo can hold anything: another machine
# wrote it, or a person with access to it. A name from it ends up in a command
# that somebody runs, so a name of any other shape is dropped when it is read.
# The first character is never a dash, so a name is never an option either.
PACKAGE_NAME_RE='^[A-Za-z0-9@_+][A-Za-z0-9@._+-]*$'
valid_package_name() { [[ "$1" =~ $PACKAGE_NAME_RE && ${#1} -le 255 ]]; }
valid_extension_id() { [[ "$1" =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*$ && "$1" != *..* && ${#1} -le 255 ]]; }
ORIGIN_RE='^[A-Za-z0-9/~._][A-Za-z0-9/~._:@%+=-]*$'
valid_origin() { [[ "$1" =~ $ORIGIN_RE && "$1" != *::* ]]; }

# shell_words <arg...>: the arguments as one line that a shell reads back as
# the same arguments. Every command that Replicant prints for a person to run
# goes through this when an argument comes from a file, a path or the repo.
shell_words() {
  local out
  printf -v out '%q ' "$@"
  printf '%s\n' "${out% }"
}

# shell_path <path>: the same for one path, with ~ for the home directory.
shell_path() {
  if [[ "$1" == "$HOME"/?* ]]; then printf '%s/%s\n' '~' "$(shell_words "${1#"$HOME"/}")"
  else shell_words "$1"; fi
}
