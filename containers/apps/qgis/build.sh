#!/bin/bash
# Build qgis.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/qgis.sif
cd "./.."
exec sbatch -J build-qgis build-app.slurm qgis
