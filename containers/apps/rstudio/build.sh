#!/bin/bash
# Build rstudio.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/rstudio.sif
cd "./.."
exec sbatch -J build-rstudio build-app.slurm rstudio
