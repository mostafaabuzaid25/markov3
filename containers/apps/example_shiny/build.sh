#!/bin/bash
# Build example_shiny.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/example_shiny.sif
cd "./.."
exec sbatch -J build-example_shiny build-app.slurm example_shiny
