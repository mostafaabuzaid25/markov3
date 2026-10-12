#!/bin/bash
# session-local Ollama on loopback + Open WebUI on BACKEND_PORT
#
# DATA_DIR lives on node-local $TMPDIR: webui.db (WAL) and chroma
# vector_db are sqlite — cross-host shm locks on NFS fail with
# 'locking protocol' and crashed sessions leave poisoned -shm/-wal.
# State is seeded from $APP_STORE/data at start and checkpointed back
# every 60s + on TERM. Checkpoints produce clean rollback-mode files on
# scratch (no live -wal/-shm transport — those carry host-local lock
# state and are unsafe to copy).
export OLLAMA_MODELS="$APP_STORE/models"
export OLLAMA_HOST="127.0.0.1:${OLLAMA_LOCAL_PORT}"
export OLLAMA_BASE_URL="http://${OLLAMA_HOST}"
export OLLAMA_BASE_URLS="${OLLAMA_BASE_URL}"
export OLLAMA_KEEP_ALIVE=-1
export WEBUI_AUTH=true
# Per-session secret — JWTs from other sessions/users cannot be replayed.
export WEBUI_SECRET_KEY="${WEBUI_SECRET_KEY:-$(openssl rand -hex 32 2>/dev/null || head -c32 /dev/urandom | od -An -tx1 | tr -d ' \n')}"
export WEBUI_SYSTEM_USER_NAME="${WEBUI_SYSTEM_USER_NAME:-$USER}"

STORE_DIR="$APP_STORE/data"
export DATA_DIR="${TMPDIR:-/tmp}/markov3-ood/webui-data"
mkdir -p "$OLLAMA_MODELS" "$STORE_DIR" "$DATA_DIR"

sync_store() {
    /opt/webui-venv/bin/python - "$DATA_DIR" "$STORE_DIR" <<'PY' 2>/dev/null
import os, shutil, sqlite3, sys
src, dst = sys.argv[1], sys.argv[2]
for root, dirs, files in os.walk(src):
    out = os.path.join(dst, os.path.relpath(root, src))
    os.makedirs(out, exist_ok=True)
    for f in files:
        s, d = os.path.join(root, f), os.path.join(out, f)
        if f.endswith(('-shm', '-wal')):
            continue
        if f.endswith(('.db', '.sqlite', '.sqlite3')):
            try:
                c = sqlite3.connect(s, timeout=30)
                c.execute('VACUUM INTO ?', (d + '.tmp',))
                c.close()
                os.replace(d + '.tmp', d)
                for e in ('-wal', '-shm'):
                    try: os.remove(d + e)
                    except OSError: pass
            except Exception:
                pass
        else:
            try:
                if not os.path.exists(d) or os.path.getmtime(s) > os.path.getmtime(d):
                    shutil.copy2(s, d)
            except Exception:
                pass
PY
}

# seed persistent state into the session working dir; drop any copied
# -shm/-wal (host-local sqlite lock state is invalid across hosts —
# sqlite rebuilds both)
cp -a "$STORE_DIR/." "$DATA_DIR/" 2>/dev/null || true
find "$DATA_DIR" \( -name '*-shm' -o -name '*-wal' \) -delete 2>/dev/null || true
( while :; do sleep 60; sync_store; done ) &

# Empty/partial stores must not suppress reseeding (scratch purges leave
# empty dirs behind); a missing manifests tree means "seed again".
if [ -d "$OLLAMA_MODELS" ] && [ ! -d "$OLLAMA_MODELS/manifests" -o -z "$(ls -A "$OLLAMA_MODELS/manifests" 2>/dev/null)" ]; then
    rm -rf "$OLLAMA_MODELS"
fi
mkdir -p "$OLLAMA_MODELS"
cp -asn /opt/ollama/models/. "$OLLAMA_MODELS/" 2>/dev/null || true
# sync persisted ollama URL to this session's dynamic port
if [ -f "$DATA_DIR/webui.db" ]; then
    /opt/webui-venv/bin/python /opt/app/webui_db_sync.py || true
fi
ollama serve >> "${TMPDIR:-/tmp}/ollama.log" 2>&1 &
(
    for i in $(seq 1 60); do
        curl -sf "http://${OLLAMA_HOST}/api/version" >/dev/null 2>&1 && break
        sleep 2
    done
    MODEL="${OLLAMA_MODEL:-llama3.2:1b}"
    # Approved models only (fail-closed): allowlisted AND already staged
    # in the baked image store — sessions never pull from the registry.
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

/opt/webui-venv/bin/open-webui serve --host 127.0.0.1 --port "$BACKEND_PORT" &
WPID=$!
trap 'sync_store; kill $WPID 2>/dev/null' TERM INT
wait $WPID
RC=$?
sync_store
exit $RC
