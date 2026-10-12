#!/bin/bash
# Build tensorboard.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/tensorboard.sif
cd "./.."
exec sbatch -J build-tensorboard build-app.slurm tensorboard
