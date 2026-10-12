#!/bin/bash
# Build paraview.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/paraview.sif
cd "./.."
exec sbatch -J build-paraview build-app.slurm paraview
