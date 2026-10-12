#!/bin/bash
#SBATCH -c 2 --mem=2G -t 30 -J copybases -o /home/mxa1026/ondemand/dev/markov3/copybases-%j.out
D=/scratch/markov3/users/mxa1026/containers/sif
for s in rhel9-xfce fedora42-xfce rhel9-ollama rhel9-gnome bc_jupyter bc_rstudio relion; do
  [ -f "$D/$s.sif" ] && { echo "skip $s"; continue; }
  cp /usr/local/ha/containers/$s.sif $D/$s.sif && echo "copied $s"
done
ls -la $D/*.sif | awk '{print $5,$NF}'
