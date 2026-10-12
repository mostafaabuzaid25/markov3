#!/bin/bash
# Build idep.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/idep.sif
cd "./.."
exec sbatch -J build-idep build-app.slurm idep
