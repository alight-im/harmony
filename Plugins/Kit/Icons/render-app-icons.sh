#!/bin/bash
# Renders the icons of Harmony's own Apps (PLUGIN_ARCHITECTURE.md, Harmony's
# Apps) from their Icon Composer documents (`<id>.icon`, SVG layers and
# `icon.json`) with Apple's `ictool`, as 512 px PNGs (`<id>.png`) beside
# them, which build-harmony-apps.sh packs into each App's `.hsr`.
#
# Usage: render-app-icons.sh [id ...]   (all when none is named)
set -euo pipefail

icons="$(cd "$(dirname "$0")" && pwd)"
ictool="/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"
[ -x "$ictool" ] || { echo "ictool not found: install Xcode with Icon Composer" >&2; exit 1; }

ids=("$@")
if [ ${#ids[@]} -eq 0 ]; then
  for document in "$icons"/*.icon; do ids+=("$(basename "$document" .icon)"); done
fi
for id in "${ids[@]}"; do
  "$ictool" "$icons/$id.icon" --export-image --output-file "$icons/$id.png" \
    --platform iOS --rendition Default --width 512 --height 512 --scale 1 > /dev/null
  echo "$id.png $(stat -f %z "$icons/$id.png") bytes"
done
