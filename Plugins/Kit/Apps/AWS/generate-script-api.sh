#!/bin/bash
# Generates the AWS App's services into its declared script API, one group
# per service, from the models pinned in Plugins/HSR/AWSModels
# (PLUGIN_ARCHITECTURE.md, Harmony's Apps, AWS). build-harmony-apps.sh runs
# it with the folder its build writes to; hsr-package then reads
# <built>/HSRAWS/Services beside the hand-written part, Apps/AWS/HSRAWS.
#
# Usage: generate-script-api.sh <built folder> [service ...]
set -euo pipefail
built="${1:?usage: generate-script-api.sh <built folder> [service ...]}"
shift
hsr="$(cd "$(dirname "$0")/../../../HSR" && pwd)"
toolchain="$HOME/Library/Developer/Toolchains/swift-6.4.2-RELEASE.xctoolchain/usr/bin"
"$toolchain/swift" build --package-path "$hsr" --product hsr-aws-codegen
rm -rf "$built/HSRAWS/Services"
"$hsr/.build/debug/hsr-aws-codegen" sources "$hsr/AWSModels" "$built/HSRAWS/Services" "$@"
