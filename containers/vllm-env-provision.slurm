#!/bin/bash
#SBATCH -p markov_cpu
#SBATCH -c 4
#SBATCH --mem=16G
#SBATCH --time=02:00:00
#SBATCH -o "/home/mxa1026/ondemand/dev/markov3/containers/vllm-provision.log"

# One-time provision of the vLLM env on scratch — runs INSIDE datasci.sif
# so the venv's /opt/py311 base is the exact runtime it will execute
# under (env is bound back at /opt/envs/vllm in the app, so shebangs/
# $ORIGIN all resolve identically).

set -euo pipefail
APPTAINER=/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer
SIF=/scratch/markov3/users/mxa1026/containers/sif/datasci.sif
ENV_HOST=/scratch/markov3/users/vllm-runtime/env
mkdir -p "$ENV_HOST"   # apptainer refuses to bind a nonexistent source

export APPTAINER_BIND="/scratch,$HOME,$TMPDIR,$ENV_HOST:/opt/envs/vllm"
export PIP_CACHE_DIR=/scratch/markov3/users/mxa1026/containers/cache/pip

$APPTAINER exec $SIF bash -eux <<'EOS'
/opt/py311/bin/python -m venv /opt/envs/vllm
/opt/envs/vllm/bin/python -m pip install --upgrade pip
# CUDA 12.8-compatible torch FIRST (cluster driver is 12.8), then the
# matching vllm release so pip keeps the pinned torch.
/opt/envs/vllm/bin/python -m pip install \
    torch==2.8.0 --index-url https://download.pytorch.org/whl/cu128
/opt/envs/vllm/bin/python -m pip install vllm==0.11.0
/opt/envs/vllm/bin/python - <<'PY'
import torch, vllm
print("torch", torch.__version__, "cuda build", torch.version.cuda)
print("vllm", vllm.__version__)
PY
EOS
echo "VLLM ENV PROVISION COMPLETE"
