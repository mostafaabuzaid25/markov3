#!/bin/bash
# Build isee.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/isee.sif
cd "./.."
exec sbatch -J build-isee build-app.slurm isee
