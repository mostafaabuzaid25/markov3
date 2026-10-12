#!/bin/bash
# ChatOSS = Open WebUI frontend + session-local Ollama, default model
# juliusai/chatoss:latest. Web path (no VNC/Firefox kiosk).
export OLLAMA_MODELS="$APP_STORE/models"
export OLLAMA_HOST="127.0.0.1:${OLLAMA_LOCAL_PORT}"
export OLLAMA_BASE_URL="http://${OLLAMA_HOST}"
export OLLAMA_BASE_URLS="${OLLAMA_BASE_URL}"
export OLLAMA_KEEP_ALIVE=-1
export DATA_DIR="$APP_STORE/data"
export WEBUI_AUTH=false
export WEBUI_SYSTEM_USER_NAME="${WEBUI_SYSTEM_USER_NAME:-$USER}"
export WEBUI_NAME="ChatOSS"
mkdir -p "$OLLAMA_MODELS" "$DATA_DIR"
# Empty/partial stores must not suppress reseeding (scratch purges leave
# empty dirs behind); a missing manifests tree means "seed again".
if [ -d "$OLLAMA_MODELS" ] && [ ! -d "$OLLAMA_MODELS/manifests" -o -z "$(ls -A "$OLLAMA_MODELS/manifests" 2>/dev/null)" ]; then
    rm -rf "$OLLAMA_MODELS"
fi
mkdir -p "$OLLAMA_MODELS"
cp -asn /opt/ollama/models/. "$OLLAMA_MODELS/" 2>/dev/null || true
if [ -f "$DATA_DIR/webui.db" ]; then
    /opt/webui-venv/bin/python /opt/app/webui_db_sync.py || true
fi
ollama serve >> "${TMPDIR:-/tmp}/ollama.log" 2>&1 &
(
    for i in $(seq 1 90); do
        curl -sf "http://${OLLAMA_HOST}/api/version" >/dev/null 2>&1 && break
        sleep 2
    done
    MODEL="${OLLAMA_MODEL:-juliusai/chatoss:latest}"
    if ! ollama list 2>/dev/null | awk 'NR>1 {print $1}' | grep -qx "$MODEL"; then
        ( flock -w 1800 9 || exit 0
          ollama pull "$MODEL" ) 9>"$APP_STORE/.model-lock"
    fi
    curl -sf "http://${OLLAMA_HOST}/api/generate" \
        -d "{\"model\":\"$MODEL\",\"prompt\":\"\",\"keep_alive\":-1}" \
        >/dev/null 2>&1 || true
) &
exec /opt/webui-venv/bin/open-webui serve --host 127.0.0.1 --port "$BACKEND_PORT"
