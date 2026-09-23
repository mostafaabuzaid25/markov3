#!/bin/bash
# Build cops.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/cops.sif
cd "./.."
exec sbatch -J build-cops build-app.slurm cops
