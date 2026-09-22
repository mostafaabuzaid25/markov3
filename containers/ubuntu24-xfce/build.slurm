#!/bin/bash
#SBATCH -p container_dev
#SBATCH --mem=12G --time=360
#SBATCH -o "ubuntu24-xfce_build.log"

# Builds ubuntu24-xfce.sif (XFCE + TigerVNC + websockify + WebKitGTK 4.1)
# and deploys it to /usr/local/ha/containers/ where the OOD apps expect it.
# Submit with:  sbatch build.slurm

module purge
module load singularity

# Keep build artifacts off $HOME — the user quota there is small and the
# fakeroot bundle + SIF easily exceed it.
export SINGULARITY_TMPDIR="/scratch/markov3/users/${USER}/.build-tmp"
export SINGULARITY_CACHEDIR="/scratch/markov3/users/${USER}/.build-tmp/cache"
mkdir -p "$SINGULARITY_CACHEDIR"
cd "$SINGULARITY_TMPDIR"

cp "${SLURM_SUBMIT_DIR}/ubuntu24-xfce.def" .

singularity build --fakeroot ubuntu24-xfce.sif ubuntu24-xfce.def
mv ubuntu24-xfce.sif /usr/local/ha/containers/
