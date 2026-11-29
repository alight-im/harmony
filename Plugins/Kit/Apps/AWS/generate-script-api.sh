#!/bin/bash
# Generates the AWS App's services as part of its script interface, one
# group per service, from the models pinned in Plugins/HSR/AWSModels
# (PLUGIN_ARCHITECTURE.md, Harmony's Apps, AWS). build-harmony-apps.sh runs
# it with the folder its build writes to; hsr-package merges
# <built>/HSRAWS.interface, as data, with the hand-written part, Apps/AWS/HSRAWS.
#
# Usage: generate-script-api.sh <built folder> [service ...]
set -euo pipefail
built="${1:?usage: generate-script-api.sh <built folder> [service ...]}"
shift
hsr="$(cd "$(dirname "$0")/../../../HSR" && pwd)"
if [ -n "${HARMONY_SWIFT_EXECUTABLE:-}" ]; then
  swift="$HARMONY_SWIFT_EXECUTABLE"
else
  swift="$(command -v swift)" || { echo "Swift is not on PATH" >&2; exit 1; }
fi
scratch="${HARMONY_HSR_SCRATCH:-$hsr/.build}"
nice -n 19 "$swift" build --package-path "$hsr" --scratch-path "$scratch" --product hsr-aws-codegen
bin="$("$swift" build --package-path "$hsr" --scratch-path "$scratch" --show-bin-path)"
"$bin/hsr-aws-codegen" interface "$hsr/AWSModels" "$built/HSRAWS.interface" "$@"
