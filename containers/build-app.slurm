#!/bin/bash
#SBATCH -p markov_cpu
#SBATCH -c 16
#SBATCH --mem=48G
#SBATCH --time=06:00:00
#SBATCH -o "/scratch/markov3/users/mxa1026/containers/logs/%x_build.out"
# Build a dedicated app SIF:  sbatch -J build-<name> containers/build-app.slurm <name>
#
# Build inputs live on scratch (rule.md layout):
#   definitions/<name>/<name>.def   — the def (canonical copy)
#   sources/common                  — /opt/ood common layer
#   sources/apps/<name>/backend.sh  — /opt/app/start-backend.sh
#   payload/apache/root             — pre-staged apache tree
#   build/<name>/                   — workspace (rootfs, common-src, apptmp)
#   sif/<name>.sif                  — output + .sha256
NAME="${1:?usage: sbatch containers/build-app.slurm <name>}"
BUILD_ROOT="/scratch/markov3/users/mxa1026/containers"
APPTAINER="/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer"
DEF="$BUILD_ROOT/definitions/$NAME/$NAME.def"
[ -f "$DEF" ] || { echo "FATAL: $DEF missing"; exit 1; }
export BUILD_ROOT APPTAINER_CACHEDIR="$BUILD_ROOT/cache/apptainer" \
  XDG_CACHE_HOME="$BUILD_ROOT/cache" \
  PIP_CACHE_DIR="$BUILD_ROOT/cache/pip" CONDA_PKGS_DIRS="$BUILD_ROOT/cache/conda" \
  MAMBA_ROOT_PREFIX="$BUILD_ROOT/cache/micromamba"
mkdir -p "$APPTAINER_CACHEDIR" "$BUILD_ROOT/logs/$NAME" "$BUILD_ROOT/sif"

# Build workspace on scratch (per-site policy; resumable/inspectable).
# APPTAINER_TMPDIR must be NODE-LOCAL: base-image extraction creates
# hardlinks (R libs in bc_rstudio) and Lustre cannot create hardlinks
# under unshare -Ur (create_inode ENOENT). /tmp on the compute nodes is
# multi-TB local disk; the .sif itself is written back to scratch (a
# plain file write is fine).
WORK="$BUILD_ROOT/build/$NAME"
# serialize same-app builds — a second job deleting our CWD kills apptainer
# with 'stale NFS file handle'
exec 9>"$BUILD_ROOT/build/.$NAME.lock"
flock -w 300 9 || { echo "FATAL: another build of $NAME holds the lock"; exit 1; }
# stale workdirs may contain userns-mapped files plain rm cannot delete
rm -rf "$WORK" 2>/dev/null || unshare -Ur rm -rf "$WORK"
mkdir -p "$WORK"
export APPTAINER_TMPDIR="${SLURM_TMPDIR:-/tmp}/ood-build-$NAME-$SLURM_JOB_ID"
mkdir -p "$APPTAINER_TMPDIR"
cd "$WORK"

# Stage the common layer fresh (fresh inodes => immune to the Lustre client
# cache that has served stale copies right after edits). Defs that read
# build/<name>/common-src/common get this copy; defs reading sources/common
# directly are unaffected.
mkdir -p common-src
cp -a "$BUILD_ROOT/sources/common" common-src/common \
    || echo "WARN: $BUILD_ROOT/sources/common unreadable"

echo "== build start: $(date -Is) name=$NAME def=$DEF ==" | tee "$BUILD_ROOT/logs/$NAME/build.log"
set -o pipefail
# Lustre throws transient errors under load (stale file handles, ENOENT
# races in parallel unsquashfs) — retry the build once before failing.
rc=1
for attempt in 1 2; do
    [ "$attempt" -gt 1 ] && {
        echo "== retry attempt $attempt after transient failure ==" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
        rm -rf "$APPTAINER_TMPDIR" "${NAME}.sif" 2>/dev/null || unshare -Ur rm -rf "$APPTAINER_TMPDIR" "${NAME}.sif"
        mkdir -p "$APPTAINER_TMPDIR"; sleep 15; }
    unshare -Ur "$APPTAINER" build "${NAME}.sif" "$DEF" \
        2>&1 | tee -a "$BUILD_ROOT/logs/$NAME/build.log" && { rc=0; break; }
done
rm -rf "$APPTAINER_TMPDIR" 2>/dev/null || unshare -Ur rm -rf "$APPTAINER_TMPDIR"
# keep only the .sif — wipe the workspace on failure too (build.log is in logs/)
[ "$rc" -eq 0 ] || {
    echo "FATAL: apptainer build failed" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
    cd "$BUILD_ROOT"; rm -rf "$WORK" 2>/dev/null || unshare -Ur rm -rf "$WORK"; exit 1; }
"$APPTAINER" exec "${NAME}.sif" true || { echo "FATAL: sif exec smoke failed"; exit 1; }
mv -f "${NAME}.sif" "$BUILD_ROOT/sif/${NAME}.sif.tmp" && \
    mv "$BUILD_ROOT/sif/${NAME}.sif.tmp" "$BUILD_ROOT/sif/${NAME}.sif"
echo "== deployed: $BUILD_ROOT/sif/${NAME}.sif ==" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
ls -la "$BUILD_ROOT/sif/${NAME}.sif" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
sha256sum "$BUILD_ROOT/sif/${NAME}.sif" > "$BUILD_ROOT/sif/${NAME}.sif.sha256"
echo "== build done: $(date -Is) ==" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
cd "$BUILD_ROOT"; rm -rf "$WORK" 2>/dev/null || unshare -Ur rm -rf "$WORK"
