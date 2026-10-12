#!/bin/bash
# Build shinyheatmaply.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/shinyheatmaply.sif
cd "./.."
exec sbatch -J build-shinyheatmaply build-app.slurm shinyheatmaply
