#!/bin/bash
# Build galaxy.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/galaxy.sif
cd "./.."
exec sbatch -J build-galaxy build-app.slurm galaxy
