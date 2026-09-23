#!/bin/bash
# Build mlflow.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/mlflow.sif
cd "./.."
exec sbatch -J build-mlflow build-app.slurm mlflow
