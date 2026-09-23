#!/bin/bash
# Build relion.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/relion.sif
cd "./.."
exec sbatch -J build-relion build-app.slurm relion
