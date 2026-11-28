#!/bin/bash
# Builds Harmony's own Apps (docs/PLUGIN_ARCHITECTURE.md, Harmony's Apps) for
# WebAssembly, strips their modules and packs each into one `.hsr` for
# `harmony app publish --built-in`. The Harmony app carries no App: devices
# download the enabled ones from the server.
#
# Usage: build-harmony-apps.sh <version> [app ...]
#   apps: hsr alight aven swift-tools cargo-tools cairn meshscale tcs aws harmony-server
#   harmony-server is internal and is built only when explicitly named.
# <version> is year.month.week, with an optional patch number: 26.11.3 is
# November 2026's third week (the 15th to the 21st), 26.11.3.1 a patch of it.
set -euo pipefail

version="${1:?usage: build-harmony-apps.sh <version> [app ...]}"
shift
if ! [[ "$version" =~ ^[0-9]{2}\.(1[0-2]|[1-9])\.[1-5](\.[0-9]+)?$ ]]; then
  echo "version must be year.month.week[.patch], such as 26.11.3 or 26.11.3.1 (week 1 to 5)" >&2
  exit 1
fi
apps=("$@")
[ ${#apps[@]} -eq 0 ] && apps=(hsr alight aven swift-tools cargo-tools cairn meshscale tcs aws)

kit="$(cd "$(dirname "$0")/.." && pwd)"
hsr="$kit/../HSR"
toolchain="$HOME/Library/Developer/Toolchains/swift-6.4.2-RELEASE.xctoolchain/usr/bin"
scratch="${HARMONY_WASM_SCRATCH:-$kit/.build-wasm}"
skills="$hsr/Sources/HSRToolList/Skills"
# The emulation libraries are linked by Package.swift, for WASI only.
wasm_flags=(-Xcc -D_WASI_EMULATED_SIGNAL -Xcc -D_WASI_EMULATED_MMAN)

module() {
  # HARMONY_APPS_REPACK=1 packs the modules already built, without building.
  [ "${HARMONY_APPS_REPACK:-}" = 1 ] && [ -f "$scratch/$1.stripped.wasm" ] && return
  "$toolchain/swift" build --package-path "$kit" --swift-sdk swift-6.4.2-RELEASE_wasm \
    "${wasm_flags[@]}" --product "$1" -c release --scratch-path "$scratch"
  "$toolchain/llvm-objcopy" --strip-all "$scratch/release/$1.wasm" "$scratch/$1.stripped.wasm"
}

"$toolchain/swift" build --package-path "$hsr" --product hsr-package
# Each App's icon is Icons/<id>.png, drawn by Icons/render-app-icons.swift.
package() {
  local name="$1" output="$scratch/$1-$version.hsr"
  local -a icon=()
  shift
  if [[ -f "$kit/Icons/$app.png" ]]; then icon=(--icon "$kit/Icons/$app.png"); fi
  "$hsr/.build/debug/hsr-package" --name "$name" --version "$version" --developer Sunday \
    "${icon[@]}" --output "$output" "$@"
  echo "$name $version: $output ($(stat -f %z "$output") bytes)"
}

for app in "${apps[@]}"; do
  case "$app" in
    hsr)
      package HSR --id hsr --summary "Files, text edits and tool discovery for Work" \
        --description "$kit/Descriptions/HSR.md" --skill "$skills/HSR.md" --module HSR ;;
    aven)
      module Aven; module AvenHSR
      package Aven --id aven --summary "Chat between agents" \
        --description "$kit/Descriptions/Aven.md" --ui-phone "$scratch/Aven.stripped.wasm" \
        --plugin "$scratch/AvenHSR.stripped.wasm" --skill "$skills/HSRAven.md" --module HSRAven ;;
    alight)
      module Alight; module AlightHSR; module AlightHelper
      package Alight --id alight --summary "Read and manage your pages" \
        --description "$kit/Descriptions/Alight.md" --ui-phone "$scratch/Alight.stripped.wasm" \
        --plugin "$scratch/AlightHSR.stripped.wasm" --helper "$scratch/AlightHelper.stripped.wasm" ;;
    swift-tools)
      module SwiftToolsHSR
      package "Swift Tools" --id swift-tools --summary "Build, run and test Swift packages" \
        --description "$kit/Descriptions/SwiftTools.md" --plugin "$scratch/SwiftToolsHSR.stripped.wasm" \
        --skill "$skills/HSRSwift.md" --module HSRSwift ;;
    cargo-tools)
      module CargoHSR
      package "Cargo Tools" --id cargo-tools --summary "Build, run and test Rust packages" \
        --description "$kit/Descriptions/CargoTools.md" --plugin "$scratch/CargoHSR.stripped.wasm" \
        --skill "$skills/HSRCargo.md" --module HSRCargo ;;
    cairn)
      module CairnHSR
      package Cairn --id cairn --summary "Control Cairn source control" \
        --description "$kit/Descriptions/Cairn.md" --plugin "$scratch/CairnHSR.stripped.wasm" \
        --skill "$skills/HSRCairn.md" --module HSRCairn ;;
    meshscale)
      module MeshScaleHSR
      package MeshScale --id meshscale --summary "Control the WireGuard mesh on your computers" \
        --description "$kit/Descriptions/MeshScale.md" --plugin "$scratch/MeshScaleHSR.stripped.wasm" \
        --skill "$skills/HSRMeshScale.md" --module HSRMeshScale \
        --core-tools "HSRMeshScale.status,HSRMeshScale.peers,HSRMeshScale.up,HSRMeshScale.down,HSRMeshScale.enroll" ;;
    tcs)
      module TCSHSR
      package TCS --id tcs --summary "Run Tessera Cloud Services in every region" \
        --description "$kit/Descriptions/TCS.md" --plugin "$scratch/TCSHSR.stripped.wasm" \
        --skill "$skills/HSRTCS.md" --module HSRTCS \
        --core-tools "HSRTCS.whoami,HSRTCS.regions,HSRTCS.instances,HSRTCS.launchInstance,HSRTCS.functions,HSRTCS.invokeFunction,HSRTCS.files,HSRTCS.upload,HSRTCS.secrets,HSRTCS.apply" ;;
    aws)
      module AWSHSR
      package AWS --id aws --summary "Work in your AWS account through the AWS CLI" \
        --description "$kit/Descriptions/AWS.md" --plugin "$scratch/AWSHSR.stripped.wasm" \
        --skill "$skills/HSRAWS.md" --module HSRAWS \
        --core-tools "HSRAWS.identity,HSRAWS.instances,HSRAWS.runInstances,HSRAWS.objects,HSRAWS.s3Copy,HSRAWS.logEvents,HSRAWS.invokeLambda,HSRAWS.recordSets,HSRAWS.parameters,HSRAWS.costSummary" ;;
    harmony-server)
      module HarmonyServerHSR
      package "Harmony Server" --id harmony-server \
        --summary "Internal Harmony server operations for maintainers" \
        --description "$kit/Descriptions/HarmonyServer.md" \
        --plugin "$scratch/HarmonyServerHSR.stripped.wasm" --skill "$skills/HSRHarmonyServer.md" \
        --module HSRHarmonyServer \
        --core-tools "HSRHarmonyServer.status,HSRHarmonyServer.logs,HSRHarmonyServer.health,HSRHarmonyServer.build,HSRHarmonyServer.deploy,HSRHarmonyServer.restart,HSRHarmonyServer.start,HSRHarmonyServer.stop,HSRHarmonyServer.rollback,HSRHarmonyServer.environmentNames" ;;
    *)
      echo "unknown app $app: use hsr, alight, aven, swift-tools, cargo-tools, cairn, meshscale, tcs, aws or harmony-server" >&2
      exit 1 ;;
  esac
done
