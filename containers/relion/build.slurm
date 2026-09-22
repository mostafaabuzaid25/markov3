#!/bin/bash
#SBATCH -p container_dev
#SBATCH --mem=12G --time=360
#SBATCH -o "relion_build.log"

# Builds relion.sif (rockylinux:9 + micromamba env /opt/relion with
# bioconda::relion) and deploys it to /usr/local/ha/containers/.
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

cp "${SLURM_SUBMIT_DIR}/relion.def" "$TMPDIR/"
cd "$TMPDIR"

singularity build --fakeroot relion.sif relion.def
mv relion.sif /usr/local/ha/containers/
