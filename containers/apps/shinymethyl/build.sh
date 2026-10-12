#!/bin/bash
# Build shinymethyl.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/shinymethyl.sif
cd "./.."
exec sbatch -J build-shinymethyl build-app.slurm shinymethyl
