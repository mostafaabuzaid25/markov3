#!/bin/bash
# Build radiant.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/radiant.sif
cd "./.."
exec sbatch -J build-radiant build-app.slurm radiant
