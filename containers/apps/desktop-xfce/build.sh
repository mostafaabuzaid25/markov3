#!/bin/bash
# Build desktop-xfce.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/desktop-xfce.sif
cd "./.."
exec sbatch -J build-desktop-xfce build-app.slurm desktop-xfce
