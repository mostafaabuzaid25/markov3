#!/bin/bash
# Build napari.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/napari.sif
cd "./.."
exec sbatch -J build-napari build-app.slurm napari
