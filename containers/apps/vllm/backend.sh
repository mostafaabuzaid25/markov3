#!/bin/bash
export LD_PRELOAD="/opt/py311/lib/libstdc++.so.6${LD_PRELOAD:+:$LD_PRELOAD}"
# torch.compile/triton need a C compiler — baked conda toolchain
export PATH="/opt/compilers/bin:$PATH"
export CC=/opt/compilers/bin/x86_64-conda-linux-gnu-cc
export CXX=/opt/compilers/bin/x86_64-conda-linux-gnu-c++
export HF_HOME="$APP_STORE/hf" HF_HUB_CACHE="$APP_STORE/hf/hub" \
       HUGGINGFACE_HUB_CACHE="$APP_STORE/hf/hub"
mkdir -p "$HF_HUB_CACHE"
nvidia-smi 2>/dev/null | head -12 || echo "WARN: no nvidia-smi"
exec /opt/envs/vllm/bin/vllm serve "${VLLM_MODEL:-Qwen/Qwen2.5-0.5B-Instruct}" \
    --host 127.0.0.1 --port "$BACKEND_PORT" \
    --download-dir "$HF_HUB_CACHE" --api-key EMPTY \
    --max-model-len 4096 --gpu-memory-utilization 0.85
