#!/bin/bash
# Build chimerax.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/chimerax.sif
cd "./.."
exec sbatch -J build-chimerax build-app.slurm chimerax
