#!/bin/bash
# code-server + session-local Ollama + authenticated OpenAI proxy + Cline.
unset VSCODE_IPC_HOOK_CLI || true

export OLLAMA_MODELS="$APP_STORE/models"
export OLLAMA_HOST="127.0.0.1:${OLLAMA_LOCAL_PORT}"
export OLLAMA_NUM_PARALLEL=1
export OLLAMA_KEEP_ALIVE=-1
mkdir -p "$OLLAMA_MODELS"
# Empty/partial stores must not suppress reseeding (scratch purges leave
# empty dirs behind); a missing manifests tree means "seed again".
if [ -d "$OLLAMA_MODELS" ] && [ ! -d "$OLLAMA_MODELS/manifests" -o -z "$(ls -A "$OLLAMA_MODELS/manifests" 2>/dev/null)" ]; then
    rm -rf "$OLLAMA_MODELS"
fi
mkdir -p "$OLLAMA_MODELS"
cp -asn /opt/ollama/models/. "$OLLAMA_MODELS/" 2>/dev/null || true
ollama serve >> "${TMPDIR:-/tmp}/ollama.log" 2>&1 &

python3 /opt/app/api_proxy.py >> "${TMPDIR:-/tmp}/api_proxy.log" 2>&1 &

# guarantee chat model + warm it (first-request latency lives here)
(
    for i in $(seq 1 90); do
        curl -sf "http://${OLLAMA_HOST}/api/version" >/dev/null 2>&1 && break
        sleep 2
    done
    MODEL="${OLLAMA_MODEL:-llama3.2:1b}"
    # Approved models only (fail-closed): allowlisted AND staged in the
    # baked image store — sessions never pull from the registry.
    ALLOW=/scratch/markov3/users/mxa1026/containers/sources/model-allowlist.txt
    grep -v '^\s*#' "$ALLOW" 2>/dev/null | sed 's/^ollama\///' | grep -qxF "$MODEL" \
        || { echo "DENY: model '$MODEL' not in approved registry" >&2; exit 1; }
    if ! ollama list 2>/dev/null | awk 'NR>1 {print $1}' | grep -qx "$MODEL"; then
        echo "FATAL: approved model '$MODEL' not staged in image store" >&2; exit 1
    fi
    curl -sf "http://${OLLAMA_HOST}/api/generate" \
        -d "{\"model\":\"$MODEL\",\"prompt\":\"\",\"keep_alive\":-1}" \
        >/dev/null 2>&1 || true
) &

# code-server user state on scratch
CODE_SERVER_DATAROOT="$APP_STORE/code-server-data"
EXT_DIR="$CODE_SERVER_DATAROOT/extensions"
mkdir -p "$EXT_DIR" "$CODE_SERVER_DATAROOT/User"
export XDG_CACHE_HOME="$APP_STORE/xdg-cache" \
       XDG_CONFIG_HOME="$APP_STORE/xdg-config" \
       XDG_DATA_HOME="$APP_STORE/xdg-data"
mkdir -p "$XDG_CACHE_HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"

# Cline only — purge retired extensions; baked Cline is linked in if the
# user's ext dir lacks a gallery install.
rm -rf "$EXT_DIR"/continue.continue-* "$HOME/.continue" \
    "$CODE_SERVER_DATAROOT/User/globalStorage/continue.continue" \
    "$EXT_DIR"/kilocode.kilo-code-* \
    "$CODE_SERVER_DATAROOT/User/globalStorage/kilocode.kilo-code"
STAGED=/opt/app/extensions/saoudrizwan.claude-dev-4.0.12
find "$EXT_DIR" -maxdepth 1 -name "saoudrizwan.claude-dev-*" -print -quit | grep -q . \
    || ln -sfn "$STAGED" "$EXT_DIR/saoudrizwan.claude-dev-4.0.12-universal"

# Cline provider config: session api_proxy, key = OOD session UUID.
CLINE_HOME="$APP_STORE/cline"
mkdir -p "$CLINE_HOME/data"
DATA="$CLINE_HOME/data" python3 - <<'PYEOF'
import json, os
d = os.environ["DATA"]
gs_path = os.path.join(d, "globalState.json")
try:    gs = json.load(open(gs_path))
except Exception: gs = {}
model = os.environ.get("CLINE_MODEL", "llama3.2:1b")
mi = {"maxTokens": 8192, "contextWindow": 131072,
      "supportsImages": False, "supportsPromptCache": False}
gs.update({
    "welcomeViewCompleted": True,
    "planModeApiProvider": "openai", "actModeApiProvider": "openai",
    "planActSeparateModelsSetting": False,
    "openAiBaseUrl": "http://127.0.0.1:%s/v1" % os.environ.get("OLLAMA_API_PORT", "11434"),
    "openAiNativeToolCall": True,
    "planModeOpenAiModelId": model, "actModeOpenAiModelId": model,
    "planModeOpenAiModelInfo": mi, "actModeOpenAiModelInfo": mi})
json.dump(gs, open(gs_path, "w"), indent=2)
sec_path = os.path.join(d, "secrets.json")
try:    sec = json.load(open(sec_path))
except Exception: sec = {}
sec["openAiApiKey"] = os.environ.get("SESSION_API_TOKEN", "")
json.dump(sec, open(sec_path, "w"))
os.chmod(sec_path, 0o600)
PYEOF
ln -sfn "$CLINE_HOME" "$HOME/.cline"

cat > "$CODE_SERVER_DATAROOT/User/settings.json" <<'SETEOF'
{
    "workbench.startupEditor": "none",
    "telemetry.telemetryLevel": "off",
    "update.mode": "none",
    "extensions.autoUpdate": false
}
SETEOF

export PASSWORD="${PASSWORD:?missing}"
export NODE_OPTIONS="--max-old-space-size=8192${NODE_OPTIONS:+ $NODE_OPTIONS}"
exec code-server \
    --auth="password" \
    --bind-addr="127.0.0.1:${BACKEND_PORT}" \
    --disable-telemetry \
    --ignore-last-opened \
    --user-data-dir="$CODE_SERVER_DATAROOT" \
    --extensions-dir="$EXT_DIR" \
    "${CS_WORKDIR:-$HOME}"
