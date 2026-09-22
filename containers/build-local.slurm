#!/bin/bash
#SBATCH -p markov_cpu
#SBATCH -c 4
#SBATCH --mem=16G
#SBATCH --time=06:00:00
#SBATCH -o "/home/mxa1026/ondemand/dev/markov3/containers/%x_build.log"

# STARTUP-PERF TEST build for images DERIVED from existing SIFs.
# singularity build localimage deadlocks extracting the base under our
# nested user namespaces, so do it manually: unsquashfs the base, run
# the post script in a writable sandbox as fake-root, repack to SIF.
#
# Usage: sbatch -J build-<name> build-local.slurm <name> <base-sif> <post.sh>

NAME="${1:?usage: <name> <base-sif> <post.sh>}"
BASE="${2:?missing base sif}"
POST="${3:?missing post.sh}"
INNER="${SLURM_SUBMIT_DIR}/build-local-inner.sh"
TESTDIR="/scratch/markov3/users/mxa1026/containers"
SING="/usr/local/software/singularity/4.3.1/bin/singularity"

[ -f "$BASE" ] || { echo "FATAL: base $BASE missing"; exit 1; }
[ -f "$POST" ] || { echo "FATAL: $POST missing"; exit 1; }
[ -f "$INNER" ] || { echo "FATAL: $INNER missing"; exit 1; }
mkdir -p "$TESTDIR"

TMP_BUILD="$TMPDIR/markov3-build-$SLURM_JOB_ID"
mkdir -p "$TMP_BUILD"
export SINGULARITY_TMPDIR="$TMP_BUILD/tmp" SINGULARITY_CACHEDIR="$TMP_BUILD/cache"
mkdir -p "$SINGULARITY_TMPDIR" "$SINGULARITY_CACHEDIR"

cd "$TMP_BUILD"
echo "== build-local start: $(date -Is) name=$NAME base=$BASE node=$(hostname) =="
unshare -Ur bash "$INNER" "$NAME" "$BASE" "$POST" "$TMP_BUILD" \
    || { echo "FATAL: localimage pipeline failed"; exit 1; }

mv -f "${NAME}.sif" "$TESTDIR/${NAME}.sif.tmp" && \
    mv "$TESTDIR/${NAME}.sif.tmp" "$TESTDIR/${NAME}.sif"
echo "== deployed: $TESTDIR/${NAME}.sif =="
ls -la "$TESTDIR/${NAME}.sif"
sha256sum "$TESTDIR/${NAME}.sif" > "$TESTDIR/${NAME}.sif.sha256"
echo "== build done: $(date -Is) =="
