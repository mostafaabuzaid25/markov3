#!/bin/bash
# Build ray.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/ray.sif
cd "./.."
exec sbatch -J build-ray build-app.slurm ray
