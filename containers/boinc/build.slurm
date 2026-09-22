#!/bin/bash
#SBATCH -p container_dev
#SBATCH --mem=16G --time=360
#SBATCH -o "/home/mxa1026/ondemand/dev/markov3/containers/boinc/build.log"

cd /home/mxa1026/ondemand/dev/markov3/containers/boinc
module purge
module load singularity
cp boinc.def $TMPDIR
cd $TMPDIR
singularity build --fakeroot boinc.sif boinc.def
mv boinc.sif /usr/local/ha/containers/
cd /home/mxa1026/ondemand/dev/markov3/containers/boinc
rm -rf $TMPDIR
