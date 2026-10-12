#!/bin/bash
# Build cellprofiler.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/cellprofiler.sif
cd "./.."
exec sbatch -J build-cellprofiler build-app.slurm cellprofiler
