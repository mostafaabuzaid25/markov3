#!/bin/bash
# Build pluto.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/pluto.sif
cd "./.."
exec sbatch -J build-pluto build-app.slurm pluto
