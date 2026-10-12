#!/bin/bash
# Markov3 OOD standard web-app lifecycle — runs INSIDE the app SIF as the
# session's foreground process.
#
#   backend (127.0.0.1:BACKEND_PORT)
#     <- Apache TLS (127.0.0.1:TLS_PORT, ready-gated loading page)
#       <- OOD proxy (0.0.0.0:OOD_PORT)
#
# Required env: OOD_PORT TLS_PORT BACKEND_PORT
# Optional env: APP_NAME APP_HEALTH_URL (default /) APP_HEALTH_TIMEOUT (300s)
#               APP_BACKEND_CMD (default /opt/app/start-backend.sh)
#               APP_STORE (created if set) TIMING_TSV APACHE_EXTRA_CONF
set -euo pipefail
source /opt/ood/bin/supervise.sh

APP_NAME="${APP_NAME:-application}"
HEALTH_URL="${APP_HEALTH_URL:-/}"
HEALTH_TIMEOUT="${APP_HEALTH_TIMEOUT:-300}"
BACKEND_CMD="${APP_BACKEND_CMD:-/opt/app/start-backend.sh}"

RUN="${TMPDIR:-/tmp}/markov3-ood"
mkdir -p "$RUN/tls" "$RUN/logs"
ts(){ date +%s%3N; }
[ -n "${TIMING_TSV:-}" ] && echo -e "T2_container_start\t$(ts)" >> "$TIMING_TSV" 2>/dev/null || true

# --- user state on scratch ---
if [ -n "${APP_STORE:-}" ]; then
    mkdir -p "$APP_STORE" || { echo "ERROR: cannot create $APP_STORE" >&2; exit 1; }
    [ -w "$APP_STORE" ] || { echo "ERROR: $APP_STORE not writable" >&2; exit 1; }
fi

echo "$(date -Is) [DIAG] app=${APP_NAME} host=$(hostname 2>/dev/null || cat /proc/sys/kernel/hostname) job=${SLURM_JOB_ID:-NA} user=${USER:-NA} store=${APP_STORE:-NA} ood_port=${OOD_PORT} tls_port=${TLS_PORT} backend_port=${BACKEND_PORT}"

# --- ephemeral session TLS cert (never baked into the SIF) ---
/opt/ood/bin/gen-cert.sh "$RUN/tls"

# --- personalized loading page (app name + host baked in) ---
mkdir -p "$RUN/loading"
sed -e "s|@@APP_NAME@@|${APP_NAME}|g" \
    -e "s|@@HOST@@|$(hostname 2>/dev/null || cat /proc/sys/kernel/hostname)|g" \
    /opt/ood/loading/index.html > "$RUN/loading/index.html"

# --- session Apache config ---
sed -e "s|@@RUN@@|$RUN|g" \
    -e "s|@@TLS_PORT@@|$TLS_PORT|g" \
    -e "s|@@BACKEND_PORT@@|$BACKEND_PORT|g" \
    -e "s|@@CERT@@|$RUN/tls/cert.pem|g" \
    -e "s|@@KEY@@|$RUN/tls/key.pem|g" \
    /opt/ood/apache/httpd.conf.template > "$RUN/httpd.conf"
[ -n "${APACHE_EXTRA_CONF:-}" ] && cp "$APACHE_EXTRA_CONF" "$RUN/app.conf"

# --- backend ---
echo "$(date -Is) [start-web] backend: $BACKEND_CMD"
$BACKEND_CMD >> "$RUN/logs/backend.log" 2>&1 &
BACKEND_PID=$!
supervise_add $BACKEND_PID backend

# --- Apache (foreground mode, supervised) ---
httpd -f "$RUN/httpd.conf" -D FOREGROUND >> "$RUN/logs/httpd.log" 2>&1 &
HTTPD_PID=$!
supervise_add $HTTPD_PID httpd

# --- OOD-facing proxy (the only non-loopback listener) ---
PYTHON_BIN="$(command -v python3 || command -v /opt/py311/bin/python3 || command -v /opt/rshiny/bin/python3)"
REMOTE_HOST=127.0.0.1 REMOTE_PORT="$TLS_PORT" PORT="$OOD_PORT" \
    "$PYTHON_BIN" /opt/ood/proxy.py >> "$RUN/logs/proxy.log" 2>&1 &
PROXY_PID=$!
supervise_add $PROXY_PID ood-proxy

# --- readiness gate: real HTTP health on the backend ---
( t0=$(date +%s)
  while true; do
    if curl -fsS -o /dev/null "http://127.0.0.1:${BACKEND_PORT}${HEALTH_URL}" 2>/dev/null; then
        touch "$RUN/ready"
        echo "$(date -Is) [start-web] READY (${APP_NAME} health ${HEALTH_URL} ok)"
        [ -n "${TIMING_TSV:-}" ] && echo -e "T4_ready\t$(ts)" >> "$TIMING_TSV" 2>/dev/null || true
        exit 0
    fi
    kill -0 $BACKEND_PID 2>/dev/null || {
        echo "$(date -Is) [start-web] backend died before ready" >&2
        echo "----- backend.log tail -----" >&2
        tail -60 "$RUN/logs/backend.log" >&2 2>/dev/null
        echo "----------------------------" >&2
        exit 1
    }
    [ $(( $(date +%s) - t0 )) -gt "$HEALTH_TIMEOUT" ] && {
        echo "$(date -Is) [start-web] readiness TIMEOUT after ${HEALTH_TIMEOUT}s" >&2
        echo "----- backend.log tail -----" >&2
        tail -60 "$RUN/logs/backend.log" >&2 2>/dev/null
        echo "----------------------------" >&2
        exit 1
    }
    sleep 0.5
  done ) &
GATE_PID=$!
supervise_add $GATE_PID readiness-gate oneshot

[ -n "${TIMING_TSV:-}" ] && echo -e "T3_app_launch\t$(ts)" >> "$TIMING_TSV" 2>/dev/null || true

# --- foreground: die with the first critical child ---
supervise_wait
RC=$?
echo "$(date -Is) [start-web] session ended rc=$RC"
exit "$RC"
