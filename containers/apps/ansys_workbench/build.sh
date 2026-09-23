#!/bin/bash
# Build ansys_workbench.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/ansys_workbench.sif
cd "./.."
exec sbatch -J build-ansys_workbench build-app.slurm ansys_workbench
