#!/bin/bash
export LD_PRELOAD="/opt/py311/lib/libstdc++.so.6${LD_PRELOAD:+:$LD_PRELOAD}"
mkdir -p "$TMPDIR/ray" "$APP_STORE"
exec /opt/envs/ray/bin/ray start --head \
    --port "${RAY_GCS_PORT:-0}" \
    --dashboard-host 127.0.0.1 --dashboard-port "$BACKEND_PORT" \
    --temp-dir "$TMPDIR/ray" \
    --object-store-memory "${RAY_OBJECT_STORE_MEM:-1000000000}" \
    --block
