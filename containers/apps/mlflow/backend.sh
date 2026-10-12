#!/bin/bash
export LD_PRELOAD="/opt/py311/lib/libstdc++.so.6${LD_PRELOAD:+:$LD_PRELOAD}"
mkdir -p "$APP_STORE/database" "$APP_STORE/artifacts"
exec /opt/envs/mlflow/bin/mlflow server \
    --host 127.0.0.1 --port "$BACKEND_PORT" \
    --backend-store-uri "sqlite:///$APP_STORE/database/mlruns.db" \
    --default-artifact-root "$APP_STORE/artifacts"
