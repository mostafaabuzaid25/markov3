#!/bin/bash
# Build esquisse.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/esquisse.sif
cd "./.."
exec sbatch -J build-esquisse build-app.slurm esquisse
