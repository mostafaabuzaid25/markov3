#!/bin/bash
#SBATCH -p markov_cpu
#SBATCH -c 4
#SBATCH --mem=16G
#SBATCH --time=06:00:00
#SBATCH --exclude=classc028t
#SBATCH -o "/home/mxa1026/ondemand/dev/markov3/containers/apps/%x_build.log"
# Build a dedicated app SIF:  sbatch -J build-<name> build-app.slurm <name>
NAME="${1:?usage: sbatch build-app.slurm <name>}"
DEF_DIR="${SLURM_SUBMIT_DIR}/${NAME}"
DEF="${DEF_DIR}/${NAME}.def"
BUILD_ROOT="/scratch/markov3/users/mxa1026/containers"
APPTAINER="/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer"
[ -f "$DEF" ] || { echo "FATAL: $DEF missing"; exit 1; }
export BUILD_ROOT APPTAINER_CACHEDIR="$BUILD_ROOT/cache/apptainer" \
  XDG_CACHE_HOME="$BUILD_ROOT/cache" \
  PIP_CACHE_DIR="$BUILD_ROOT/cache/pip" CONDA_PKGS_DIRS="$BUILD_ROOT/cache/conda" \
  MAMBA_ROOT_PREFIX="$BUILD_ROOT/cache/micromamba"
mkdir -p "$APPTAINER_CACHEDIR" \
         "$BUILD_ROOT/logs/$NAME" "$BUILD_ROOT/definitions/$NAME" "$BUILD_ROOT/sif"
cp "$DEF" "$BUILD_ROOT/definitions/$NAME/${NAME}.def"
# Build workspace: prefer node-local Slurm $TMPDIR (ext4 handles the
# uid/hardlink cases Lustre+unshare -Ur can choke on, e.g. gnome's
# polkit/gdm files). Fall back to scratch when TMPDIR is unset/small.
WORK="${TMPDIR:-}/$NAME"
# Node-local workdir must fit: extracted base (~2.5x base sif) + apptainer
# bundle + %post payloads. Scale the requirement to the base image size.
BASE_IMG=$(awk '/^From:/ {print $2; exit}' "$DEF")
base_kb=$(du -k "$BASE_IMG" 2>/dev/null | cut -f1); base_kb=${base_kb:-0}
need_kb=$((12*1024*1024 + base_kb*5/2))
if [ -z "${TMPDIR:-}" ] || \
   [ "$(df -k --output=avail "$TMPDIR" 2>/dev/null | tail -1)" -lt "$need_kb" ]; then
    WORK="$BUILD_ROOT/build/$NAME"
fi
rm -rf "$WORK"; mkdir -p "$WORK"
# Keep apptainer's own temp (base-image extraction, bundle) inside WORK —
# node-local ext4 handles uid/xattr ops Lustre+unshare -Ur cannot.
export APPTAINER_TMPDIR="$WORK/apptmp"
mkdir -p "$APPTAINER_TMPDIR"
cd "$WORK"
echo "== build start: $(date -Is) name=$NAME ==" | tee "$BUILD_ROOT/logs/$NAME/build.log"
set -o pipefail
unshare -Ur "$APPTAINER" build "${NAME}.sif" "$DEF" \
    2>&1 | tee -a "$BUILD_ROOT/logs/$NAME/build.log" || {
    echo "FATAL: apptainer build failed" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"; exit 1; }
"$APPTAINER" exec "${NAME}.sif" true || { echo "FATAL: sif exec smoke failed"; exit 1; }
mv -f "${NAME}.sif" "$BUILD_ROOT/sif/${NAME}.sif.tmp" && \
    mv "$BUILD_ROOT/sif/${NAME}.sif.tmp" "$BUILD_ROOT/sif/${NAME}.sif"
echo "== deployed: $BUILD_ROOT/sif/${NAME}.sif ==" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
ls -la "$BUILD_ROOT/sif/${NAME}.sif" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
sha256sum "$BUILD_ROOT/sif/${NAME}.sif" > "$BUILD_ROOT/sif/${NAME}.sif.sha256"
echo "== build done: $(date -Is) ==" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
