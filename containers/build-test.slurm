#!/bin/bash
#SBATCH -p markov_cpu
#SBATCH -c 4
#SBATCH --mem=16G
#SBATCH --time=06:00:00
#SBATCH -o "/home/mxa1026/ondemand/dev/markov3/containers/%x_build.log"

# STARTUP-PERF TEST build — deploys to the TEST image dir on scratch,
# NOT the production /usr/local/ha/containers/. Build runs in node-local
# $TMPDIR (never fakeroot on /scratch); only the finished .sif is moved.
#
# Usage:  sbatch -J build-<name> build-test.slurm <defname>
#   e.g.: sbatch -J build-rshiny build-test.slurm rshiny

NAME="${1:?usage: sbatch build-test.slurm <name>  (expects <name>/<name>.def)}"
DEF_DIR="${SLURM_SUBMIT_DIR}/${NAME}"
DEF="${DEF_DIR}/${NAME}.def"
TESTDIR="/scratch/markov3/users/mxa1026/containers"
SING="/usr/local/software/singularity/4.3.1/bin/singularity"

[ -f "$DEF" ] || { echo "FATAL: $DEF missing"; exit 1; }
mkdir -p "$TESTDIR"

TMP_BUILD="$TMPDIR/markov3-build-$SLURM_JOB_ID"
mkdir -p "$TMP_BUILD"
export SINGULARITY_TMPDIR="$TMP_BUILD/tmp"
export SINGULARITY_CACHEDIR="$TMP_BUILD/cache"
mkdir -p "$SINGULARITY_TMPDIR" "$SINGULARITY_CACHEDIR"

cp "$DEF" "$TMP_BUILD/"
cd "$TMP_BUILD"
echo "== build start: $(date -Is) name=$NAME node=$(hostname) =="
# --fakeroot needs /etc/subuid mappings (none exist on this cluster).
# unshare -Ur maps us to uid 0 inside a user namespace instead — the
# build's %post then runs as fake-root on node-local $TMPDIR storage.
unshare -Ur "$SING" build "${NAME}.sif" "${NAME}.def" || {
    echo "FATAL: singularity build failed"; exit 1; }

# smoke test: image runs, reports
"$SING" exec "${NAME}.sif" true || { echo "FATAL: sif exec smoke failed"; exit 1; }
"$SING" exec "${NAME}.sif" ls /opt 2>/dev/null | head -10

mv -f "${NAME}.sif" "$TESTDIR/${NAME}.sif.tmp" && \
    mv "$TESTDIR/${NAME}.sif.tmp" "$TESTDIR/${NAME}.sif"
echo "== deployed: $TESTDIR/${NAME}.sif =="
ls -la "$TESTDIR/${NAME}.sif"
sha256sum "$TESTDIR/${NAME}.sif" > "$TESTDIR/${NAME}.sif.sha256"
echo "== build done: $(date -Is) =="
