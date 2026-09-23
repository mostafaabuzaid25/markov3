#!/bin/bash
# Build matlab.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/matlab.sif
cd "./.."
exec sbatch -J build-matlab build-app.slurm matlab
