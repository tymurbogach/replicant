#!/bin/bash
# demo-world.sh <dir>: build an invented setup with the real CLI, for pictures.
#
# Two machines, "studio" and "nomad", save into one repo called "dotfiles". The
# home, the repo, the remote and the history are made here, and every command
# that could read the real machine is a stub. A picture of the panel made from
# this holds no name, path, package or commit of the person who made it.
#
# It writes in <dir>: status.json and data.js, which panel-shot.sh reads.
set -euo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
CLI="$HERE/../bin/replicant"
W="$(realpath -m -- "${1:?usage: tests/demo-world.sh <dir>}")"
[[ ! -e "$W" ]] || { echo "demo-world: $W already exists" >&2; exit 1; }
OMARCHY="${OMARCHY_PATH:-/usr/share/omarchy}"
mkdir -p "$W/bin"

for tool in omarchy hyprctl systemctl systemd-inhibit gh omarchy-hw-laptop omarchy-theme-list fc-list; do
  printf '#!/bin/sh\nexit 1\n' > "$W/bin/$tool"
done
printf '#!/bin/sh\n[ "$1" = reload ]\n' > "$W/bin/hyprctl"
cat > "$W/bin/pacman" <<'SH'
#!/bin/sh
case "$1 ${PACMAN_SET:-}" in
  "-Qqen nomad") printf '%s\n' base git jq ;;
  "-Qqen "*) printf '%s\n' base git jq blender krita ;;
  "-Qqem "*) [ "${PACMAN_SET:-}" = nomad ] || printf '%s\n' spotify-player ;;
esac
SH
chmod +x "$W/bin"/*
printf '[user]\n\tname = Alex\n\temail = alex@example.com\n[init]\n\tdefaultBranch = main\n' > "$W/gitconfig"
export PATH="$W/bin:$PATH" GIT_CONFIG_GLOBAL="$W/gitconfig" GIT_CONFIG_SYSTEM=/dev/null
export OMARCHY_PATH="$OMARCHY" REPLICANT_CATALOG_URL="file:///nonexistent"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME
git init -q --bare "$W/dotfiles.git"

plugin() { # <home> <id> <name> [config-json]
  local d="$1/.config/omarchy/plugins/$2"
  mkdir -p "$d"
  jq -nc --arg id "$2" --arg name "$3" '{schemaVersion: 1, id: $id, name: $name, version: "1.2.0"}' > "$d/manifest.json"
  git -C "$d" init -q
  git -C "$d" remote add origin "https://github.com/example/${2##*.}"
  if [[ -n "${4:-}" ]]; then printf '%s\n' "$4" > "$1/.config/omarchy/${2##*.}.json"; fi
}
home() { # <name> <theme>
  local h="$W/$1/home"
  mkdir -p "$h/.config" "$h/.local/bin" "$h/.local/state/omarchy/current" "$h/.local/state/omarchy/defaults" \
    "$h/.ssh" "$h/.config/environment.d"
  local d
  for d in alacritty btop foot ghostty git hypr kitty lazygit omarchy opencode starship.toml tmux; do
    [[ -e "$OMARCHY/config/$d" ]] && cp -R "$OMARCHY/config/$d" "$h/.config/"
  done
  chmod -R u+w "$h/.config"
  ln -s "$OMARCHY/themes/$2" "$h/.local/state/omarchy/current/theme"
  printf '%s\n' "$2" > "$h/.local/state/omarchy/current/theme.name"
  printf 'nvim\n' > "$h/.local/state/omarchy/defaults/editor"
  mkdir -p "$h/.config/nvim/lua"; printf 'require("config")\n' > "$h/.config/nvim/init.lua"
  printf 'return {}\n' > "$h/.config/nvim/lua/config.lua"
  printf '#!/bin/sh\necho backup\n' > "$h/.local/bin/backup-photos"; chmod +x "$h/.local/bin/backup-photos"
  # Not a key: the panel says what a secret is and never what it holds.
  printf 'invented for a picture\n' > "$h/.ssh/id_ed25519"; chmod 600 "$h/.ssh/id_ed25519"
  printf 'WEATHER_KEY=demo\nEDITOR=nvim\nLANG_SERVER=demo\n' > "$h/.config/environment.d/60-secrets.conf"
  chmod 600 "$h/.config/environment.d/60-secrets.conf"
  plugin "$h" example.weather "Weather" '{"city": "Oslo"}'
  plugin "$h" example.focus "Focus timer"
}
# as <machine> <hours ago> <replicant args...>
as() {
  local m="$1" when; when="$(( $(date +%s) - $2 * 3600 )) +0000"; shift 2
  HOME="$W/$m/home" OMARCHY_REPLICANT_HOME="$W/$m/data" REPLICANT_MACHINE="$m" PACMAN_SET="$m" \
    REPLICANT_PROFILE="${PROFILE_OF[$m]}" GIT_AUTHOR_DATE="$when" GIT_COMMITTER_DATE="$when" \
    "$CLI" "$@" >> "$W/log" 2>&1 || { echo "demo-world: '$m $*' failed, see $W/log" >&2; exit 1; }
}
declare -A PROFILE_OF=([studio]=desktop [nomad]=laptop)
edit() { printf '%s\n' "$3" >> "$W/$1/home/$2"; }

home studio tokyo-night
plugin "$W/studio/home" example.moon "Moon phase"
as studio 340 init
as studio 339 key init
as studio 339 save --all -m "First save from studio"
git -C "$W/studio/data/repo" remote add origin "$W/dotfiles.git"
git -C "$W/studio/data/repo" push -q -u origin main

home nomad tokyo-night
as nomad 200 clone "$W/dotfiles.git"
as nomad 200 key import "$W/studio/data/keys/identity.txt"
as nomad 199 scope hypr/monitors.lua profile
edit nomad .config/hypr/monitors.lua '-- 2256x1504, scale 1.5'
as nomad 198 save --all -m "Give the laptop its own monitor layout"
edit nomad .config/hypr/bindings.lua 'o.bind("SUPER + B", "Browser", "omarchy-launch-browser")'
as nomad 75 save --all -m "Bind SUPER + B to the browser"

as studio 52 pull
as studio 52 restore --apply --yes --only shortcuts
as studio 51 scope hypr/monitors.lua profile
edit studio .config/hypr/looknfeel.lua '-- softer corners'
as studio 50 save --all -m "Round the window corners a little more"
edit studio .config/ghostty/config 'font-size = 13'
as studio 27 save --all -m "Raise the terminal font to 13"
edit studio .config/nvim/init.lua 'vim.o.relativenumber = true'
as studio 3 save --all -m "Turn on relative line numbers in Neovim"
if [[ "${DEMO_STATE:-saved}" == busy ]]; then
  edit studio .config/hypr/input.lua '-- faster key repeat'
  edit studio .config/kitty/kitty.conf 'font_size 13'
fi

ask() { HOME="$W/studio/home" OMARCHY_REPLICANT_HOME="$W/studio/data" REPLICANT_MACHINE=studio \
  REPLICANT_PROFILE=desktop "$CLI" "$@" 2>> "$W/log"; }
# The remote is a folder here. The panel links to it only when it is an address.
ask status --json --fetch | jq -c '.remote = "git@github.com:alex/dotfiles.git"' > "$W/status.json"
{
  printf 'p.recent = %s;\n' "$(ask log --json -n 6)"
  printf 'p.suggestions = %s;\n' "$(ask suggest --json)"
  printf 'p.backups = %s;\n' "$(ask backups-json)"
} > "$W/data.js"
echo "$W"
