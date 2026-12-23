#!/bin/bash
# make-pictures.sh: draw preview.png and docs/images/ again, from invented data.
#
# demo-world.sh builds the machines, panel-shot.sh renders the panel offscreen
# with a stock theme, and Chromium lays the renders out. No picture holds
# anything from the machine that runs this. Look at every file before a commit.
set -euo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd -- "$HERE/.." && pwd)"
for tool in quickshell magick chromium; do
  command -v "$tool" >/dev/null 2>&1 || { echo "make-pictures: needs $tool" >&2; exit 2; }
done
W=$(mktemp -d /tmp/rp-pictures.XXXXXX); trap 'rm -rf -- "$W"' EXIT
DEMO_STATE=busy "$HERE/demo-world.sh" "$W/demo" >/dev/null
data=$(<"$W/demo/data.js")

shot() { # <name> <tab> <open cards> <js>
  HOME="$W/demo/studio/home" OMARCHY_REPLICANT_HOME="$W/demo/studio/data" PATH="$W/demo/bin:$PATH" \
    STATUS="$W/demo/status.json" SHOT_STATIC=1 QT_SCALE_FACTOR=2 \
    "$HERE/panel-shot.sh" "$W/$1.raw.png" "$2" "$3" "$data $4" >/dev/null
  # The panel sits on black. What is left after the trim is the panel.
  magick "$W/$1.raw.png" -bordercolor black -border 1 -trim +repage "$W/$1.png"
}
shot overview overview "" "" &
shot configs configs appearance 'p.openRow = "hypr/looknfeel.lua"' &
SCROLL=380 shot settings settings "set:Touchpad" "" &
shot restore restore "" "" &
wait
mkdir -p "$ROOT/docs/images"
for name in overview configs settings restore; do
  [[ -f "$W/$name.png" ]] || { echo "make-pictures: no render of $name" >&2; exit 1; }
  magick "$W/$name.png" -strip -colors 255 -define png:compression-level=9 "$ROOT/docs/images/$name.png"
done

cp "$HERE/fixtures/preview.html" "$W/preview.html"
chromium --headless=new --disable-gpu --hide-scrollbars --user-data-dir="$W/browser" \
  --window-size=1600,800 --force-device-scale-factor=1.5 \
  --screenshot="$W/preview.png" "file://$W/preview.html" >/dev/null 2>&1
magick "$W/preview.png" -strip -define png:compression-level=9 "$ROOT/preview.png"
magick identify "$ROOT/preview.png" "$ROOT"/docs/images/*.png
