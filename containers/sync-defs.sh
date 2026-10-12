#!/bin/bash
# sync-defs.sh — mirror scratch-only container build sources into the repo.
# Scratch purges have deleted definitions/, sources/common, and payloads
# twice now; the repo is the durable copy. Run before/after build waves
# and after editing any def on scratch:
#   bash containers/sync-defs.sh
set -e
ROOT=/scratch/markov3/users/mxa1026/containers
REPO=/home/mxa1026/ondemand/dev/markov3/containers

mkdir -p "$REPO/definitions" "$REPO/common"

# mirror definitions/ (delete stale app dirs first)
for d in "$REPO/definitions"/*/; do
    a=$(basename "$d")
    [ -d "$ROOT/definitions/$a" ] || rm -rf "$d"
done
cp -a "$ROOT/definitions/." "$REPO/definitions/"

# mirror the /opt/ood common layer
cp -a "$ROOT/sources/common/." "$REPO/common/"

# per-app %files payloads are large (tarballs) — record only what exists
( cd "$ROOT/sources/apps" 2>/dev/null && find . -maxdepth 2 -type f -printf '%p\t%s\n' ) \
    > "$REPO/app-sources.manifest" || true

echo "synced: $(ls "$REPO/definitions" | wc -l) defs, common $(cat "$REPO/common/VERSION" 2>/dev/null)"
