#!/bin/bash
#SBATCH -p container_dev
#SBATCH --mem=16G --time=360
# NOTE: --fakeroot requires subuid mapping which only exists on the
# container_dev nodes; GPU nodes reject it. GPU is a runtime concern
# (singularity --nv), not needed to build the image.
#SBATCH -o "/home/mxa1026/ondemand/dev/markov3/containers/rhel9-ollama/ollama_build.log"

# Source of truth for this container definition lives in the OOD dev repo:
#   /home/mxa1026/ondemand/dev/markov3/containers/rhel9-ollama/
# The built image is deployed to /usr/local/ha/containers/ (used by the apps).

cd /home/mxa1026/ondemand/dev/markov3/containers/rhel9-ollama

module purge
module load singularity

cp rhel9-ollama.def $TMPDIR
cd $TMPDIR

singularity build --fakeroot rhel9-ollama.sif rhel9-ollama.def
mv rhel9-ollama.sif /usr/local/ha/containers/

cd /home/mxa1026/ondemand/dev/markov3/containers/rhel9-ollama
rm -rf $TMPDIR
