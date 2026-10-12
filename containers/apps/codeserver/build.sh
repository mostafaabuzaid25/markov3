#!/bin/bash
# Build codeserver.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/codeserver.sif
cd "./.."
exec sbatch -J build-codeserver build-app.slurm codeserver
