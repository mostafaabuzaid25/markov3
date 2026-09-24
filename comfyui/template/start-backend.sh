#!/bin/bash
# ComfyUI server — models/output/input/user all persist under APP_STORE
# via --base-directory (scratch). HF downloads cache on scratch too.
export LD_PRELOAD="/opt/py311/lib/libstdc++.so.6${LD_PRELOAD:+:$LD_PRELOAD}"
# --base-directory redirects every ComfyUI data path under APP_STORE —
# the full expected tree must exist (custom_nodes included).
mkdir -p "$APP_STORE"/{models,output,input,user,temp,custom_nodes}
# seed the built-in custom nodes (websocket_image_save) on first run
if [ ! -e "$APP_STORE/custom_nodes/.seeded" ]; then
    cp -a /opt/ComfyUI/custom_nodes/. "$APP_STORE/custom_nodes/" 2>/dev/null || true
    touch "$APP_STORE/custom_nodes/.seeded"
fi
export HF_HUB_CACHE="$APP_STORE/hf"
export HF_HOME="$APP_STORE/hf"
mkdir -p "$HF_HUB_CACHE"
EXTRA_ARGS=()
if ! /opt/envs/comfyui/bin/python -c "import torch,sys;sys.exit(0 if torch.cuda.is_available() else 1)" 2>/dev/null; then
    echo "WARN: no CUDA device — ComfyUI will run CPU-only" >&2
    EXTRA_ARGS+=(--cpu)
fi
exec /opt/envs/comfyui/bin/python /opt/ComfyUI/main.py \
    --listen 127.0.0.1 --port "${BACKEND_PORT}" \
    --base-directory "$APP_STORE" \
    --preview-method auto "${EXTRA_ARGS[@]}"
