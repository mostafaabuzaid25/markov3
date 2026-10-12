#!/bin/bash
# Build streamlit.sif — submits a Slurm build job; SIF lands in
# /scratch/markov3/users/mxa1026/containers/sif/streamlit.sif
cd "./.."
exec sbatch -J build-streamlit build-app.slurm streamlit
