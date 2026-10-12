#!/bin/bash
#SBATCH -p markov_cpu
#SBATCH -c 4
#SBATCH --mem=16G
#SBATCH --time=06:00:00
#SBATCH -o "/home/mxa1026/ondemand/dev/markov3/containers/%x_build.log"

# STARTUP-PERF TEST build for images DERIVED from existing SIFs.
# unsquashfs wedges/hardlink-fails on this cluster's kernels and plain
# squashfuse_ll cannot use /dev/fuse in Slurm jobs, so extraction goes
# through `apptainer exec` (setuid starter mounts the image) + tar pipe.
# Everything lives under BUILD_ROOT on scratch — no /tmp, no $HOME deps.
#
# Usage: sbatch -J build-<name> build-local.slurm <name> <base-sif> <post.sh>

NAME="${1:?usage: <name> <base-sif> <post.sh>}"
BASE="${2:?missing base sif}"
POST="${3:?missing post.sh}"
POST="$(readlink -f "$POST")"
INNER="${SLURM_SUBMIT_DIR}/build-local-inner.sh"
BUILD_ROOT="/scratch/markov3/users/mxa1026/containers"
APPTAINER="/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer"

[ -f "$BASE" ] || { echo "FATAL: base $BASE missing"; exit 1; }
[ -f "$POST" ] || { echo "FATAL: $POST missing"; exit 1; }
[ -f "$INNER" ] || { echo "FATAL: $INNER missing"; exit 1; }

# scratch-only build env (task requirement — no ~/.cache, no /tmp trees)
export BUILD_ROOT
export APPTAINER_CACHEDIR="$BUILD_ROOT/cache/apptainer"
export APPTAINER_TMPDIR="$BUILD_ROOT/tmp/apptainer"
export XDG_CACHE_HOME="$BUILD_ROOT/cache"
export PIP_CACHE_DIR="$BUILD_ROOT/cache/pip"
export CONDA_PKGS_DIRS="$BUILD_ROOT/cache/conda"
export MAMBA_ROOT_PREFIX="$BUILD_ROOT/cache/micromamba"
export HF_HOME="$BUILD_ROOT/cache/huggingface"
export HUGGINGFACE_HUB_CACHE="$BUILD_ROOT/cache/huggingface/hub"
export JULIA_DEPOT_PATH="$BUILD_ROOT/cache/julia"
export npm_config_cache="$BUILD_ROOT/cache/npm"
mkdir -p "$APPTAINER_CACHEDIR" "$APPTAINER_TMPDIR" "$BUILD_ROOT/logs/$NAME" \
         "$BUILD_ROOT/definitions/$NAME" "$BUILD_ROOT/sif"

# snapshot the exact build inputs
cp "$POST" "$BUILD_ROOT/definitions/$NAME/post.sh" 2>/dev/null || true
cp "$INNER" "$BUILD_ROOT/definitions/$NAME/build-local-inner.sh" 2>/dev/null || true

WORK="$BUILD_ROOT/build/$NAME"
if [ "${RESUME:-0}" = "1" ] && [ -x "$WORK/rootfs/bin/bash" ]; then
    echo "== RESUME mode: keeping existing rootfs =="
else
    rm -rf "$WORK"; mkdir -p "$WORK"
fi

echo "== build-local start: $(date -Is) name=$NAME base=$BASE ==" | tee "$BUILD_ROOT/logs/$NAME/build.log"
set -o pipefail
bash "$INNER" "$NAME" "$BASE" "$POST" "$WORK" "$APPTAINER" \
    2>&1 | tee -a "$BUILD_ROOT/logs/$NAME/build.log" \
    || { echo "FATAL: localimage pipeline failed" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"; exit 1; }

mv -f "$WORK/${NAME}.sif" "$BUILD_ROOT/sif/${NAME}.sif.tmp" && \
    mv "$BUILD_ROOT/sif/${NAME}.sif.tmp" "$BUILD_ROOT/sif/${NAME}.sif"
echo "== deployed: $BUILD_ROOT/sif/${NAME}.sif ==" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
ls -la "$BUILD_ROOT/sif/${NAME}.sif" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
sha256sum "$BUILD_ROOT/sif/${NAME}.sif" > "$BUILD_ROOT/sif/${NAME}.sif.sha256"
echo "== build done: $(date -Is) ==" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
