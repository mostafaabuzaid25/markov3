#!/bin/bash
#SBATCH -p markov_cpu
#SBATCH -c 4
#SBATCH --mem=16G
#SBATCH --time=06:00:00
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
# Stage the exact def the submitter saw. Lustre client caching has served
# stale def copies to compute nodes right after regeneration — prefer the
# def content passed via --export=DEFB64=$(base64 -w0 <def>) over re-reading
# the file on the compute node.
if [ -n "${DEFB64:-}" ]; then
    echo "$DEFB64" | base64 -d > "$BUILD_ROOT/definitions/$NAME/${NAME}.def"
else
    cp "$DEF" "$BUILD_ROOT/definitions/$NAME/${NAME}.def"
fi
DEF="$BUILD_ROOT/definitions/$NAME/${NAME}.def"
# Build workspace on scratch (per-site policy; resumable/inspectable).
# apptainer's own temp goes inside it too — extraction and %post file ops
# work on Lustre under unshare -Ur; only rpm payload unpack does not, so
# web images %files-inject a pre-staged apache payload instead of dnf.
WORK="$BUILD_ROOT/build/$NAME"
# stale workdirs may contain userns-mapped files plain rm cannot delete
rm -rf "$WORK" 2>/dev/null || unshare -Ur rm -rf "$WORK"
mkdir -p "$WORK"
export APPTAINER_TMPDIR="$WORK/apptmp"
mkdir -p "$APPTAINER_TMPDIR"
cd "$WORK"
# Stage the common layer the submitter saw — same stale-read hazard as the
# def. COMMONB64=$(tar czf - -C containers common | base64 -w0); extract to
# common-src/ (fresh inodes => immune to the Lustre client cache). The def's
# %files copies common-src/common -> /opt/ood. Fallback: plain cp from the
# repo (the %post VERSION guard will catch any staleness it introduces).
mkdir -p common-src
if [ -n "${COMMONB64:-}" ]; then
    printf '%s' "$COMMONB64" | base64 -d | tar xzf - -C common-src
else
    cp -a /home/mxa1026/ondemand/dev/markov3/containers/common common-src/common \
      2>/dev/null || echo "WARN: COMMONB64 unset and repo common unreadable"
fi
echo "== build start: $(date -Is) name=$NAME ==" | tee "$BUILD_ROOT/logs/$NAME/build.log"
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
[ "$rc" -eq 0 ] || {
    echo "FATAL: apptainer build failed" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"; exit 1; }
"$APPTAINER" exec "${NAME}.sif" true || { echo "FATAL: sif exec smoke failed"; exit 1; }
mv -f "${NAME}.sif" "$BUILD_ROOT/sif/${NAME}.sif.tmp" && \
    mv "$BUILD_ROOT/sif/${NAME}.sif.tmp" "$BUILD_ROOT/sif/${NAME}.sif"
echo "== deployed: $BUILD_ROOT/sif/${NAME}.sif ==" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
ls -la "$BUILD_ROOT/sif/${NAME}.sif" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
sha256sum "$BUILD_ROOT/sif/${NAME}.sif" > "$BUILD_ROOT/sif/${NAME}.sif.sha256"
echo "== build done: $(date -Is) ==" | tee -a "$BUILD_ROOT/logs/$NAME/build.log"
