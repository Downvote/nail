#!/usr/bin/env bash
# Draws the find banner the way the game builds it (see banner.luau):
#   tools/uipreview/banner.sh OUT.png FONTS_DIR
# FONTS_DIR holds Fredoka.ttf, for the lettering. Run from the repo root.
set -euo pipefail
out="$1"
font="$2/Fredoka.ttf"
work="$(mktemp -d)"
lune run tools/uipreview/banner strings "$work/strings.json"
node tools/uipreview/shoot.cjs measure "$work/strings.json" "$work/widths.json" "$font"
lune run tools/uipreview/banner html "$work/widths.json" "$work/page.html"
node tools/uipreview/shoot.cjs shoot "$work/page.html" "$out" "$font" assets/textures/BannerAtlas.png
rm -rf "$work"
