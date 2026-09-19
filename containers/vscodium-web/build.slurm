#!/bin/bash
#SBATCH -p container_dev
#SBATCH --mem=16G --time=360
#SBATCH -o "/home/mxa1026/ondemand/dev/markov3/containers/vscodium-web/build.log"

cd /home/mxa1026/ondemand/dev/markov3/containers/vscodium-web
module purge
module load singularity
cp vscodium-web.def $TMPDIR
cd $TMPDIR
singularity build --fakeroot vscodium-web.sif vscodium-web.def
mv vscodium-web.sif /usr/local/ha/containers/
cd /home/mxa1026/ondemand/dev/markov3/containers/vscodium-web
rm -rf $TMPDIR
