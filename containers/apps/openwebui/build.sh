#!/bin/bash
# Build openwebui.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/openwebui.sif
cd "./.."
exec sbatch -J build-openwebui build-app.slurm openwebui
