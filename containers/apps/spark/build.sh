#!/bin/bash
# Build spark.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/spark.sif
cd "./.."
exec sbatch -J build-spark build-app.slurm spark
