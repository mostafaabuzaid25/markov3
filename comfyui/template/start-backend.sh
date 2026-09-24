#!/bin/bash
# ComfyUI server — models/output/input/user all persist under APP_STORE
# via --base-directory (scratch). HF downloads cache on scratch too.
export LD_PRELOAD="/opt/py311/lib/libstdc++.so.6${LD_PRELOAD:+:$LD_PRELOAD}"
mkdir -p "$APP_STORE/models" "$APP_STORE/output" "$APP_STORE/input" "$APP_STORE/user"
export HF_HUB_CACHE="$APP_STORE/hf"
export HF_HOME="$APP_STORE/hf"
mkdir -p "$HF_HUB_CACHE"
nvidia-smi 2>/dev/null | head -12 || echo "WARN: no nvidia-smi — running CPU-only"
exec /opt/envs/comfyui/bin/python /opt/ComfyUI/main.py \
    --listen 127.0.0.1 --port "${BACKEND_PORT}" \
    --base-directory "$APP_STORE" \
    --preview-method auto
