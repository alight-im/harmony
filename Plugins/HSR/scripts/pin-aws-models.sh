#!/bin/bash
# Pins the AWS service models the HSRAWS generator reads (AWSModels/): for
# every service the installed AWS CLI v2 knows, botocore's own
# `service-2.json`, `paginators-1.json` and `waiters-2.json` (minified,
# xz-compressed, otherwise as AWS ships them) and `cli.tsv`, the CLI's own
# command names for the service, its operations and waiters, read from the
# CLI's command table so names match `aws` exactly. VERSION records the CLI.
#
# Usage: pin-aws-models.sh            (needs an `aws` installed with Python,
#                                       such as Homebrew's or pip's)
# Then rebuild: the tool list and the service modules regenerate from it.
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
out="$here/AWSModels"
aws_bin="$(readlink -f "$(command -v aws)")"
python="$(dirname "$aws_bin")/python"
[ -x "$python" ] || python="$(dirname "$aws_bin")/python3"
[ -x "$python" ] || { echo "no Python beside $aws_bin: install the AWS CLI with Homebrew or pip to pin models" >&2; exit 1; }
version="$("$aws_bin" --version 2>&1 | cut -d' ' -f1)"

staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
timeout 900 "$python" - "$staging" <<'PY'
import json, os, sys
from awscli.clidriver import create_clidriver
import awscli
from awscli.botocore import xform_name
staging = sys.argv[1]
data = os.path.join(os.path.dirname(awscli.__file__), "botocore", "data")
driver = create_clidriver()
for cli_name, command in sorted(driver._get_command_table().items()):
    try:
        model = command.service_model
    except Exception:
        continue  # a CLI customization, not a service
    if model is None:
        continue
    service = model.service_name
    versions = sorted(os.listdir(os.path.join(data, service)))
    source = os.path.join(data, service, versions[-1])
    target = os.path.join(staging, service)
    os.makedirs(target, exist_ok=True)
    for name in ("service-2.json", "paginators-1.json", "waiters-2.json"):
        path = os.path.join(source, name)
        if os.path.exists(path):
            with open(path) as f:
                document = json.load(f)
            with open(os.path.join(target, name), "w") as f:
                json.dump(document, f, separators=(",", ":"), sort_keys=True)
    lines = ["service\t%s\t%s" % (service, cli_name)]
    table = command._get_command_table()
    for name, operation in sorted(table.items()):
        operation_model = getattr(operation, "_operation_model", None)
        if operation_model is not None:
            lines.append("operation\t%s\t%s" % (operation_model.name, name))
    if "wait" in table:
        # The CLI names each waiter command with botocore's xform_name.
        waiters = driver.session.get_waiter_model(service)
        for name in sorted(waiters.waiter_names):
            lines.append("waiter\t%s\t%s" % (name, xform_name(name, "-")))
    with open(os.path.join(target, "cli.tsv"), "w") as f:
        f.write("\n".join(lines) + "\n")
PY
find "$staging" -type f -exec xz -9e -T0 {} +
rm -rf "$out"
mv "$staging" "$out"
trap - EXIT
printf '%s\n' "$version" > "$out/VERSION"
echo "pinned $(ls -d "$out"/*/ | wc -l | tr -d ' ') services from $version: $(du -sh "$out" | cut -f1)"
