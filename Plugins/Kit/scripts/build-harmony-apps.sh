#!/bin/bash
# Builds Harmony's own Apps (docs/PLUGIN_ARCHITECTURE.md, Harmony's Apps) and
# packs each into one `.hsr` for `harmony app publish`. The Harmony app
# carries no App: devices download the enabled ones from the server.
#
# Every App is a folder of Apps/ with its App.klist (PLUGIN_ARCHITECTURE.md,
# Writing App.klist); this script only loops over them. For each it builds
# the WebAssembly modules the klist names (`hsr-package --plan`), runs the
# folder's generate-script-api.sh when it has one, and packages the folder:
# `hsr-package <folder> --built <folder of built modules>`. The version is
# Harmony's release version, the build number the time of packaging.
#
# Usage: build-harmony-apps.sh [App folder name ...]
#   With none, every App folder but the internal ones (Internal in App.klist,
#   such as HarmonyServer), which are built only when named.
#
# HARMONY_APPS_FROM=<folder> repackages the `.hsr` files there (`<id>.hsr`)
# instead of building modules: each App keeps its modules and gains its new
# interface and version. Modules named in HARMONY_APPS_REBUILD
# (space-separated files, such as "AvenHSR.wasm") are still built.
# HARMONY_SWIFT_EXECUTABLE and HARMONY_HSR_SCRATCH select the host Swift
# and its build scratch; HARMONY_WASM_SCRATCH holds the WebAssembly builds.
# HARMONY_LLVM_OBJCOPY_EXECUTABLE overrides the tool used to strip them.
set -euo pipefail

kit="$(cd "$(dirname "$0")/.." && pwd)"
hsr="$kit/../HSR"
if [ -n "${HARMONY_SWIFT_EXECUTABLE:-}" ]; then
  swift="$HARMONY_SWIFT_EXECUTABLE"
else
  swift="$(command -v swift)" || { echo "Swift is not on PATH" >&2; exit 1; }
fi
hsr_scratch="${HARMONY_HSR_SCRATCH:-$hsr/.build}"
export HARMONY_SWIFT_EXECUTABLE="$swift" HARMONY_HSR_SCRATCH="$hsr_scratch"
scratch="${HARMONY_WASM_SCRATCH:-$kit/.build-wasm}"
built="$scratch/built"
from="${HARMONY_APPS_FROM:-}"
rebuild=" ${HARMONY_APPS_REBUILD:-} "
# The emulation libraries are linked by Package.swift, for WASI only.
wasm_flags=(-Xcc -D_WASI_EMULATED_SIGNAL -Xcc -D_WASI_EMULATED_MMAN)

# Debug: a packaging tool needs no optimized swift-syntax build.
nice -n 19 "$swift" build --package-path "$hsr" --scratch-path "$hsr_scratch" --product hsr-package
package="$("$swift" build --package-path "$hsr" --scratch-path "$hsr_scratch" --show-bin-path)/hsr-package"
mkdir -p "$built"

folders=("$@")
named=1
if [ ${#folders[@]} -eq 0 ]; then
  named=0
  for folder in "$kit"/Apps/*/; do folders+=("$(basename "$folder")"); done
fi

for name in "${folders[@]}"; do
  folder="$kit/Apps/$name"
  [ -f "$folder/App.klist" ] || { echo "$folder has no App.klist" >&2; exit 1; }
  plan="$("$package" "$folder" --plan)"
  if grep -qx internal <<< "$plan" && [ "$named" = 0 ]; then continue; fi
  id="$(sed -n 's/^app //p' <<< "$plan")"
  options=(--built "$built" --output "$scratch/$name.hsr")
  [ -n "$from" ] && [ -f "$from/$id.hsr" ] && options+=(--from "$from/$id.hsr")
  while read -r word file; do
    [ "$word" = build ] || continue
    # Repackaging keeps the old module unless it is to be rebuilt.
    if [ -n "$from" ] && [ -f "$from/$id.hsr" ] && [[ "$rebuild" != *" $file "* ]]; then
      rm -f "$built/$file"
      continue
    fi
    product="${file%.wasm}"
    version="$("$swift" --version)"
    if ! [[ "$version" =~ (^|[[:space:]])Swift[[:space:]]version[[:space:]]6\.4\.2([[:space:]]|$) ]]; then
      echo "The Swift 6.4.2 WebAssembly SDK needs Swift 6.4.2; selected compiler reports: $version" >&2
      exit 1
    fi
    if [ -n "${HARMONY_LLVM_OBJCOPY_EXECUTABLE:-}" ]; then
      objcopy="$HARMONY_LLVM_OBJCOPY_EXECUTABLE"
      [ -x "$objcopy" ] || { echo "Configured llvm-objcopy is not executable: $objcopy" >&2; exit 1; }
    else
      objcopy="$(dirname "$swift")/llvm-objcopy"
      if [ ! -x "$objcopy" ]; then
        objcopy="$(command -v llvm-objcopy)" || { echo "llvm-objcopy is not on PATH" >&2; exit 1; }
      fi
    fi
    nice -n 19 "$swift" build --package-path "$kit" --swift-sdk swift-6.4.2-RELEASE_wasm \
      "${wasm_flags[@]}" --product "$product" -c release --scratch-path "$scratch"
    "$objcopy" --strip-all "$scratch/release/$product.wasm" "$built/$file"
  done <<< "$plan"
  if [ -x "$folder/generate-script-api.sh" ]; then "$folder/generate-script-api.sh" "$built"; fi
  "$package" "$folder" "${options[@]}"
done
