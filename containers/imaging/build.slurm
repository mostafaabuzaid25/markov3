#!/bin/bash
#SBATCH -p container_dev
#SBATCH --mem=12G --time=360
#SBATCH -o "imaging_build.log"

# Builds imaging.sif and deploys to /usr/local/ha/containers/.
module purge
module load singularity
export SINGULARITY_TMPDIR="$TMPDIR/build-tmp"
export SINGULARITY_CACHEDIR="$TMPDIR/build-tmp/cache"
mkdir -p "$SINGULARITY_CACHEDIR"
cp "${SLURM_SUBMIT_DIR}/imaging.def" "$TMPDIR/"
cd "$TMPDIR"
singularity build --fakeroot imaging.sif imaging.def
mv imaging.sif /usr/local/ha/containers/
