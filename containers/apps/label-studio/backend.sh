#!/bin/bash
export LD_PRELOAD="/opt/py311/lib/libstdc++.so.6${LD_PRELOAD:+:$LD_PRELOAD}"
export LABEL_STUDIO_BASE_DATA_DIR="$APP_STORE/data"
export LABEL_STUDIO_LOCAL_FILES_SERVING_ENABLED=true
export LABEL_STUDIO_LOCAL_FILES_DOCUMENT_ROOT="$APP_STORE/files"
mkdir -p "$LABEL_STUDIO_BASE_DATA_DIR" "$LABEL_STUDIO_LOCAL_FILES_DOCUMENT_ROOT"
exec /opt/envs/labelstudio/bin/label-studio start \
    --host 127.0.0.1 --port "$BACKEND_PORT" --no-browser
