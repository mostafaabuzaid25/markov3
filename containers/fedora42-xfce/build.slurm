#!/bin/bash
#SBATCH -p container_dev
#SBATCH --mem=12G --time=360
#SBATCH -o "fedora42-xfce_build.log"

# Builds fedora42-xfce.sif (XFCE kiosk + TurboVNC + websockify +
# WebKitGTK 4.1 + ChatOSS) and deploys it to /usr/local/ha/containers/.
# Submit with:  sbatch build.slurm
#
# NOTE: build in Slurm's node-local $TMPDIR, NOT /scratch — fakeroot rpm
# unpacking fails on the network filesystem. $HOME quota is too small for
# the singularity cache, so it also goes under $TMPDIR.

module purge
module load singularity

export SINGULARITY_TMPDIR="$TMPDIR/build-tmp"
export SINGULARITY_CACHEDIR="$TMPDIR/build-tmp/cache"
mkdir -p "$SINGULARITY_CACHEDIR"

cp "${SLURM_SUBMIT_DIR}/fedora42-xfce.def" "$TMPDIR/"
cd "$TMPDIR"

singularity build --fakeroot fedora42-xfce.sif fedora42-xfce.def
mv fedora42-xfce.sif /usr/local/ha/containers/
