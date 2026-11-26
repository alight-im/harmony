#!/usr/bin/env bash
#
# Migrates Harmony V1 data (the C++ core's ~/.harmony) into a new V2 database
# and file store, on the box where V1 runs. See docs/DATA.md, "Migration from V1".
#
#   migrate-v1.sh --importer /root/harmony-migrate --out /home/ubuntu/harmony-v2
#
# In order: preflight (tools, disk space, memory), backup of the source to a
# dated tarball with a SHA-256 checksum, import into <out>/data and
# <out>/files, verification, summary.
#
# It does not stop or start any service and never writes under the source:
# the backup and the output are new files elsewhere. It does not switch the
# server to the new directories.
#
# Options:
#   --importer FILE     the harmony-migrate executable (required)
#   --out DIR           the new output directory (required; must not exist unless --rerun)
#   --source DIR        the V1 data directory (default /home/ubuntu/.harmony)
#   --owner ID          the Clerk user id of the root store (default: HARMONY_OWNER from <source>/server.env)
#   --backup-dir DIR    where the tarball goes (default /home/ubuntu/harmony-backups)
#   --chown USER:GROUP  give the output to this user and group at the end
#   --rerun             use an output directory that exists: import again over it
#   --verify-only       skip the backup and the import; verify an earlier import
#   --deep-every N      verification compares the bytes of one blob in N (default 50)

set -euo pipefail

source_dir=/home/ubuntu/.harmony
backup_dir=/home/ubuntu/harmony-backups
importer=
out=
owner=
chown_to=
rerun=0
verify_only=0
deep_every=50

die() { echo "error: $*" >&2; exit 1; }
say() { echo "==> $*"; }

while [ $# -gt 0 ]; do
  case "$1" in
    --importer) importer=${2:?--importer needs a value}; shift 2 ;;
    --out) out=${2:?--out needs a value}; shift 2 ;;
    --source) source_dir=${2:?--source needs a value}; shift 2 ;;
    --owner) owner=${2:?--owner needs a value}; shift 2 ;;
    --backup-dir) backup_dir=${2:?--backup-dir needs a value}; shift 2 ;;
    --chown) chown_to=${2:?--chown needs a value}; shift 2 ;;
    --deep-every) deep_every=${2:?--deep-every needs a value}; shift 2 ;;
    --rerun) rerun=1; shift ;;
    --verify-only) verify_only=1; shift ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown option $1" ;;
  esac
done

[ -n "$importer" ] || die "--importer is required"
[ -n "$out" ] || die "--out is required"

# --- Preflight ----------------------------------------------------------------

say "Preflight"
for tool in tar gzip df du awk date; do
  command -v "$tool" >/dev/null 2>&1 || die "$tool is not installed"
done
if command -v sha256sum >/dev/null 2>&1; then
  sha256() { sha256sum "$@"; }
  sha256_check() { sha256sum -c "$@"; }
elif command -v shasum >/dev/null 2>&1; then
  sha256() { shasum -a 256 "$@"; }
  sha256_check() { shasum -a 256 -c "$@"; }
else
  die "neither sha256sum nor shasum is installed"
fi

[ -x "$importer" ] || die "$importer is not an executable file"
"$importer" --help >/dev/null 2>&1 || die "$importer does not run on this machine (wrong architecture or missing libraries?)"
[ -d "$source_dir/store" ] || die "$source_dir has no store/ directory: not a V1 data directory"

if [ -z "$owner" ]; then
  env_file="$source_dir/server.env"
  [ -f "$env_file" ] || die "no --owner given and $env_file does not exist"
  owner=$(grep -E '^(export[[:space:]]+)?HARMONY_OWNER=' "$env_file" | tail -n 1 | sed -E 's/^(export[[:space:]]+)?HARMONY_OWNER=//; s/^"(.*)"$/\1/; s/^'"'"'(.*)'"'"'$/\1/' || true)
  [ -n "$owner" ] || die "HARMONY_OWNER is not set in $env_file; pass --owner"
fi

# The nearest existing ancestor of a path, for df.
existing_parent() {
  local path=$1
  while [ ! -e "$path" ]; do path=$(dirname "$path"); done
  echo "$path"
}
available_kb() { df -Pk "$(existing_parent "$1")" | awk 'NR==2 {print $4}'; }
filesystem_of() { df -Pk "$(existing_parent "$1")" | awk 'NR==2 {print $1}'; }

case "$(cd "$out" 2>/dev/null && pwd -P || echo "$out")/" in
  "$(cd "$source_dir" && pwd -P)"/*) die "--out is inside the source directory" ;;
esac
case "$(cd "$backup_dir" 2>/dev/null && pwd -P || echo "$backup_dir")/" in
  "$(cd "$source_dir" && pwd -P)"/*) die "--backup-dir is inside the source directory" ;;
esac

if [ -e "$out" ] && [ "$rerun" -eq 0 ] && [ "$verify_only" -eq 0 ]; then
  die "$out already exists; the import goes into a NEW directory (use --rerun to import again over it)"
fi
if [ "$verify_only" -eq 1 ]; then
  [ -d "$out/data" ] && [ -d "$out/files" ] || die "--verify-only needs an earlier import in $out"
fi

source_kb=$(du -sk "$source_dir" | awk '{print $1}')
need_backup_kb=$((source_kb + source_kb / 5))
need_out_kb=$((source_kb + source_kb / 5))
if [ "$verify_only" -eq 1 ]; then
  need_backup_kb=0
  need_out_kb=0
fi
echo "source:      $source_dir ($((source_kb / 1024)) MiB), owner $owner"
echo "backup dir:  $backup_dir (free $(( $(available_kb "$backup_dir") / 1024 )) MiB, need $((need_backup_kb / 1024)) MiB)"
echo "output dir:  $out (free $(( $(available_kb "$out") / 1024 )) MiB, need $((need_out_kb / 1024)) MiB)"
if [ "$(filesystem_of "$backup_dir")" = "$(filesystem_of "$out")" ]; then
  [ "$(available_kb "$out")" -ge $((need_backup_kb + need_out_kb)) ] \
    || die "not enough free disk space: backup and output share a filesystem and need $(((need_backup_kb + need_out_kb) / 1024)) MiB together"
else
  [ "$(available_kb "$backup_dir")" -ge "$need_backup_kb" ] || die "not enough free disk space for the backup"
  [ "$(available_kb "$out")" -ge "$need_out_kb" ] || die "not enough free disk space for the output"
fi
if [ -r /proc/meminfo ]; then
  available_mb=$(awk '/^MemAvailable:/ {print int($2 / 1024)}' /proc/meminfo)
  echo "memory:      ${available_mb} MiB available (the importer streams and keeps only one conversation in memory)"
  [ "$available_mb" -ge 150 ] || echo "warning: very little memory is available; the import may be killed. Free some or retry later." >&2
fi

low_priority=()
command -v nice >/dev/null 2>&1 && low_priority+=(nice -n 10)
command -v ionice >/dev/null 2>&1 && low_priority+=(ionice -c 2 -n 7)

# --- Backup -------------------------------------------------------------------

stamp=$(date -u +%Y%m%dT%H%M%SZ)
backup="$backup_dir/harmony-$stamp.tar.gz"
if [ "$verify_only" -eq 0 ]; then
  say "Backup to $backup"
  mkdir -p "$backup_dir"
  set +e
  "${low_priority[@]}" tar -C "$(dirname "$source_dir")" -cf - "$(basename "$source_dir")" | "${low_priority[@]}" gzip -3 > "$backup"
  status=("${PIPESTATUS[@]}")
  set -e
  # tar exits 1 when a file changed while it was read (V1 may still be running): the copy is usable, say so.
  if [ "${status[0]}" -eq 1 ]; then
    echo "note: some files changed while they were read (V1 is still running); this backup is not a single instant." >&2
  elif [ "${status[0]}" -ne 0 ]; then
    rm -f "$backup"
    die "tar failed (exit ${status[0]}); the partial backup was removed"
  fi
  [ "${status[1]}" -eq 0 ] || { rm -f "$backup"; die "gzip failed (exit ${status[1]})"; }
  (cd "$backup_dir" && sha256 "$(basename "$backup")" > "$(basename "$backup").sha256")
  (cd "$backup_dir" && sha256_check "$(basename "$backup").sha256")
  gzip -t "$backup"
  echo "backup: $backup ($(du -k "$backup" | awk '{print int($1 / 1024)}') MiB)"
  echo "sha256: $(cut -d' ' -f1 "$backup.sha256")"
fi

# --- Import and verify --------------------------------------------------------

mkdir -p "$out"
if [ "$verify_only" -eq 0 ]; then
  say "Import into $out"
  "${low_priority[@]}" "$importer" --source "$source_dir" --owner "$owner" --data "$out/data" --files "$out/files" --report "$out/import-report.txt" \
    | tee "$out/import-summary.txt"
fi

say "Verify"
verify_status=0
"${low_priority[@]}" "$importer" --verify --deep-every "$deep_every" --source "$source_dir" --owner "$owner" --data "$out/data" --files "$out/files" --report "$out/verify-report.txt" \
  | tee "$out/verify-summary.txt" || verify_status=$?

if [ -n "$chown_to" ]; then
  chown -R "$chown_to" "$out"
  if [ "$verify_only" -eq 0 ]; then chown -R "$chown_to" "$backup_dir"; fi
fi

# --- Summary ------------------------------------------------------------------

say "Summary"
if [ "$verify_only" -eq 0 ]; then
  echo "backup:        $backup"
  echo "backup sha256: $(cut -d' ' -f1 "$backup.sha256")"
fi
echo "V2 data:       $out/data"
echo "V2 files:      $out/files"
echo "import report: $out/import-report.txt"
echo "verify report: $out/verify-report.txt"
grep -E '^Issues:' "$out/import-summary.txt" 2>/dev/null | sed 's/^/import  /' || true
grep -E '^Issues:' "$out/verify-summary.txt" 2>/dev/null | sed 's/^/verify  /' || true
if [ "$verify_status" -ne 0 ]; then
  echo "VERIFICATION FAILED: see $out/verify-report.txt. Nothing was switched; V1 is untouched." >&2
  exit "$verify_status"
fi
echo "Verification passed. Nothing was switched: V1 is untouched and still serving."
echo "To use the result: set HARMONY_DATA_DIRECTORY=$out/data and HARMONY_FILES_DIRECTORY=$out/files, then restart the V2 server."
