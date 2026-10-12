#!/bin/bash
# Build mathematica.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/mathematica.sif
cd "./.."
exec sbatch -J build-mathematica build-app.slurm mathematica
