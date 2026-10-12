#!/bin/bash
# Build jupyter.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/jupyter.sif
cd "./.."
exec sbatch -J build-jupyter build-app.slurm jupyter
