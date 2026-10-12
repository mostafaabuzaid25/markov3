#!/bin/bash
export LD_PRELOAD="/opt/py311/lib/libstdc++.so.6${LD_PRELOAD:+:$LD_PRELOAD}"
# torch.compile/triton need a C compiler — baked conda toolchain
export PATH="/opt/compilers/bin:$PATH"
export CC=/opt/compilers/bin/x86_64-conda-linux-gnu-cc
export CXX=/opt/compilers/bin/x86_64-conda-linux-gnu-c++
# Approved shared model store (admin-staged, read-only) + runtime offline —
# sessions never download from Hugging Face (rule.md AI supply chain).
export HF_HOME="/scratch/markov3/users/mxa1026/containers/models/hf" \
       HF_HUB_CACHE="/scratch/markov3/users/mxa1026/containers/models/hf/hub" \
       HUGGINGFACE_HUB_CACHE="/scratch/markov3/users/mxa1026/containers/models/hf/hub" \
       HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1
# Belt-and-braces: re-check the allowlist inside the backend too.
ALLOW=/scratch/markov3/users/mxa1026/containers/sources/model-allowlist.txt
grep -qxF "${VLLM_MODEL}" <(grep -v '^\s*#' "$ALLOW") || {
  echo "DENY: model '${VLLM_MODEL}' not in approved registry" >&2; exit 1; }
nvidia-smi 2>/dev/null | head -12 || echo "WARN: no nvidia-smi"
# --root-path: the session sits behind the OOD /node/<h>/<p>/ path —
# FastAPI emits prefixed URLs (Swagger /docs fetches
# /node/<h>/<p>/openapi.json instead of /openapi.json → OOD root 404),
# and vLLM strips root_path from incoming request paths, so both
# stripped and prefixed requests route correctly.
exec /opt/envs/vllm/bin/vllm serve "${VLLM_MODEL:-Qwen/Qwen2.5-0.5B-Instruct}" \
    --host 127.0.0.1 --port "$BACKEND_PORT" \
    --root-path "/node/${host}/${port}" \
    --download-dir "$HF_HUB_CACHE" --api-key EMPTY \
    --max-model-len 4096 --gpu-memory-utilization 0.85
