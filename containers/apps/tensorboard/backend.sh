#!/bin/bash
export LD_PRELOAD="/opt/py311/lib/libstdc++.so.6${LD_PRELOAD:+:$LD_PRELOAD}"
LOGDIR="${TENSORBOARD_LOGDIR:-$APP_STORE/logs}"
[ -f "$LOGDIR" ] && LOGDIR="$(dirname "$LOGDIR")"
[ -d "$LOGDIR" ] || LOGDIR="$APP_STORE/logs"
mkdir -p "$LOGDIR"
exec /opt/envs/tensorboard/bin/tensorboard \
    --logdir "$LOGDIR" --host 127.0.0.1 --port "$BACKEND_PORT"
