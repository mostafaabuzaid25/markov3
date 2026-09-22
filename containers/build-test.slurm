#!/bin/bash
#SBATCH -p markov_cpu
#SBATCH -c 4
#SBATCH --mem=16G
#SBATCH --time=06:00:00
#SBATCH -o "/home/mxa1026/ondemand/dev/markov3/containers/%x_build.log"

# STARTUP-PERF TEST build — deploys to BUILD_ROOT/sif on scratch.
# Everything (workspace, caches, logs) lives under BUILD_ROOT — no /tmp,
# no $HOME deps, no /usr/local/ha/containers writes.
#
# Usage:  sbatch -J build-<name> build-test.slurm <defname>
#   e.g.: sbatch -J build-rshiny build-test.slurm rshiny

NAME="${1:?usage: sbatch build-test.slurm <name>  (expects <name>/<name>.def)}"
DEF_DIR="${SLURM_SUBMIT_DIR}/${NAME}"
DEF="${DEF_DIR}/${NAME}.def"
BUILD_ROOT="/scratch/markov3/users/mxa1026/containers"
APPTAINER="/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer"

[ -f "$DEF" ] || { echo "FATAL: $DEF missing"; exit 1; }

export BUILD_ROOT
export APPTAINER_CACHEDIR="$BUILD_ROOT/cache/apptainer"
export APPTAINER_TMPDIR="$BUILD_ROOT/tmp/apptainer"
export XDG_CACHE_HOME="$BUILD_ROOT/cache"
export PIP_CACHE_DIR="$BUILD_ROOT/cache/pip"
export CONDA_PKGS_DIRS="$BUILD_ROOT/cache/conda"
export MAMBA_ROOT_PREFIX="$BUILD_ROOT/cache/micromamba"
export HF_HOME="$BUILD_ROOT/cache/huggingface"
export JULIA_DEPOT_PATH="$BUILD_ROOT/cache/julia"
export npm_config_cache="$BUILD_ROOT/cache/npm"
mkdir -p "$APPTAINER_CACHEDIR" "$APPTAINER_TMPDIR" \
         "$BUILD_ROOT/logs/$NAME" "$BUILD_ROOT/definitions/$NAME" "$BUILD_ROOT/sif"

# snapshot the exact build input
cp "$DEF" "$BUILD_ROOT/definitions/$NAME/${NAME}.def"

WORK="$BUILD_ROOT/build/$NAME"
rm -rf "$WORK"; mkdir -p "$WORK"
cp "$DEF" "$WORK/"
cd "$WORK"
echo "== build start: $(date -Is) name=$NAME ==" | tee "$BUILD_ROOT/logs/$NAME/build.log"
# --fakeroot needs /etc/subuid mappings (none exist). unshare -Ur maps
# us to uid 0 inside a user namespace — %post runs as fake-root.
set -o pipefail
unshare -Ur "$APPTAINER" build "${NAME}.sif" "${NAME}.def" \
    2>&1 | tee -a "$BUILD_ROOT/logs/$NAME/build.log" || {
    echo "FATAL: apptainer build failed" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"; exit 1; }

# smoke test: image runs, reports
"$APPTAINER" exec "${NAME}.sif" true || { echo "FATAL: sif exec smoke failed"; exit 1; }
"$APPTAINER" exec "${NAME}.sif" ls /opt 2>/dev/null | head -10

mv -f "${NAME}.sif" "$BUILD_ROOT/sif/${NAME}.sif.tmp" && \
    mv "$BUILD_ROOT/sif/${NAME}.sif.tmp" "$BUILD_ROOT/sif/${NAME}.sif"
echo "== deployed: $BUILD_ROOT/sif/${NAME}.sif ==" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
ls -la "$BUILD_ROOT/sif/${NAME}.sif" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
sha256sum "$BUILD_ROOT/sif/${NAME}.sif" > "$BUILD_ROOT/sif/${NAME}.sif.sha256"
echo "== build done: $(date -Is) ==" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
