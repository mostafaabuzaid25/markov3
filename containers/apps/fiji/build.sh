#!/bin/bash
# Build fiji.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/fiji.sif
cd "./.."
exec sbatch -J build-fiji build-app.slurm fiji
