#!/bin/bash
# Build chatoss.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/chatoss.sif
cd "./.."
exec sbatch -J build-chatoss build-app.slurm chatoss
