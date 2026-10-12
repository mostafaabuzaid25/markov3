#!/bin/bash
# Build shinygo.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/shinygo.sif
cd "./.."
exec sbatch -J build-shinygo build-app.slurm shinygo
