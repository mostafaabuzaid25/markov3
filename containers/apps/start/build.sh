#!/bin/bash
# Build start.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/start.sif
cd "./.."
exec sbatch -J build-start build-app.slurm start
