#!/bin/bash
# Build desktop-gnome.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/desktop-gnome.sif
cd "./.."
exec sbatch -J build-desktop-gnome build-app.slurm desktop-gnome
