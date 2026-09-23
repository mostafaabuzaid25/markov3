#!/bin/bash
# Build label-studio.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/label-studio.sif
cd "./.."
exec sbatch -J build-label-studio build-app.slurm label-studio
