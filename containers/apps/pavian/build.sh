#!/bin/bash
# Build pavian.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/pavian.sif
cd "./.."
exec sbatch -J build-pavian build-app.slurm pavian
