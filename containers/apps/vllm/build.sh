#!/bin/bash
# Build vllm.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/vllm.sif
cd "./.."
exec sbatch -J build-vllm build-app.slurm vllm
