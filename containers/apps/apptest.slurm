#!/bin/bash
#SBATCH -p markov_cpu -c 7 --mem=8G --time=00:40:00
#SBATCH -o /scratch/markov3/users/mxa1026/apptest-%x-%j.out
# End-to-end OOD-like test of a dedicated app SIF:
#   runs the app's own before+script logic inside the image, then drives
#   HTTP through the real chain  proxy.py:OOD_PORT -> Apache TLS -> backend.
# Usage: sbatch -J apptest-<app> apptest.slurm <app>
set -u
APP="${1:?usage: sbatch apptest.slurm <app>}"
export USER="${USER:-mxa1026}"
APPT=/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer
SIF=/scratch/markov3/users/mxa1026/containers/sif/${APP}.sif
WORK=/scratch/markov3/users/mxa1026/apptest-${APP}-${SLURM_JOB_ID}
mkdir -p "$WORK"
cd "$WORK"
# hostname(1) is not guaranteed in the job env — prefer Slurm's node name.
export host="${SLURMD_NODENAME:-$(hostname 2>/dev/null || cat /proc/sys/kernel/hostname)}"

# --- emulate OOD before.sh: three unique ports + session dir ---
port=4$((RANDOM % 5000 + 1000))
OOD_PORT=$port
TLS_PORT=$((port + 1))
BACKEND_PORT=$((port + 2))
export port OOD_PORT TLS_PORT BACKEND_PORT
export OLLAMA_LOCAL_PORT=$((port + 3)) OLLAMA_API_PORT=$((port + 4))
export password=testpass SESSION_ID="test-${SLURM_JOB_ID}" api_key="test-${SLURM_JOB_ID}" api_port=$OLLAMA_API_PORT
export TMPDIR="${TMPDIR:-/tmp}"
export TIMING_TSV="$WORK/timing.tsv"
export HOME=$WORK   # session-home: keep test state contained
mkdir -p "$HOME"

# --- fetch the app's rendered script body (the %s part) ---
APPDIR=/home/mxa1026/ondemand/dev/markov3/$APP
[ -f "$APPDIR/template/script.sh.erb" ] || { echo "FATAL: no script.sh.erb"; exit 1; }
# crude ERB strip: the web scripts have no <%= %> deps except password/host
sed -e 's/<%=[^%]*%>/test/g' -e 's/<%[^%]*%>//g' "$APPDIR/template/script.sh.erb" > script.sh
chmod +x script.sh

# jupyter-family: before.sh normally renders config.py — emulate the bits
# script.sh depends on (CONFIG_FILE, SERVER_TYPE, NOTEBOOK_ROOT).
if [ "$APP" = jupyter ] || [ "$APP" = spark ]; then
    # the crude ERB strip turned SERVER_TYPE's default into "test"
    sed -i 's/^export SERVER_TYPE=.*/export SERVER_TYPE="lab"/' script.sh
    export CONFIG_FILE="$WORK/config.py" SERVER_TYPE=lab NOTEBOOK_ROOT="$WORK"
    cat > "$CONFIG_FILE" <<PYEOF
c.NotebookApp.ip = '127.0.0.1'
c.NotebookApp.port = ${BACKEND_PORT}
c.NotebookApp.base_url = '/node/${host}/${port}/'
c.NotebookApp.open_browser = False
c.NotebookApp.allow_origin = '*'
c.NotebookApp.notebook_dir = '${WORK}'
c.NotebookApp.disable_check_xsrf = True
c.NotebookApp.token = ''
c.NotebookApp.password = ''
PYEOF
fi

# --- run inside the app SIF ---
# HOME is already $WORK — bind it once plus scratch + TMPDIR (session runtime state).
export APPTAINER_BIND="$WORK,/scratch,$TMPDIR"
echo "== apptest: $APP sif=$SIF work=$WORK ports=$OOD_PORT/$TLS_PORT/$BACKEND_PORT =="
"$APPT" exec "$SIF" bash -c '
    set -e
    export HOME="'"$WORK"'"
    bash '"$WORK"'/script.sh > '"$WORK"'/session.log 2>&1 &
    SESS=$!
    # wait for the OOD-facing proxy port, then drive HTTP through it
    ok=""
    for i in $(seq 1 40); do
        curl -fsS -o /dev/null "http://127.0.0.1:'"$OOD_PORT"'/" 2>/dev/null && { ok=1; break; }
        sleep 0.5
    done
    echo "proxy-first-response: ${ok:-FAIL}"
    # loading gate should serve the loading page until ready
    body=$(curl -fsS "http://127.0.0.1:'"$OOD_PORT"'/" 2>/dev/null | head -c 400 || true)
    echo "first-body: $(echo "$body" | head -c 120)"
    # poll the readiness endpoint until the gate flips (or timeout)
    ready=""
    for i in $(seq 1 480); do
        curl -fsS -o /dev/null "http://127.0.0.1:'"$OOD_PORT"'/__ood_ready" 2>/dev/null && { ready=1; break; }
        kill -0 $SESS 2>/dev/null || { echo "session process died"; break; }
        sleep 0.5
    done
    echo "ready: ${ready:-TIMEOUT} after ~$((i/2))s"
    if [ -n "$ready" ]; then
        # post-ready: the real app must answer through the whole chain.
        # jupyter-family serves only under its base_url (/node/HOST/PORT/);
        # everything else answers at /.
        APP_PATH="/"
        [ "'"$APP"'" = jupyter ] || [ "'"$APP"'" = spark ] && APP_PATH="/node/'"$host"'/'"$port"'/"
        code=$(curl -sS -o '"$WORK"'/page.out -w "%{http_code}" "http://127.0.0.1:'"$OOD_PORT"'$APP_PATH" || true)
        echo "app-through-chain HTTP: $code"
        [ "$code" = 200 ] || [ "$code" = 302 ] && echo "RESULT: PASS" || echo "RESULT: FAIL(http=$code)"
    else
        echo "RESULT: FAIL(no-ready)"
    fi
    tail -40 '"$WORK"'/session.log
    # inner service logs (backend/httpd/proxy) land under $TMPDIR/markov3-ood,
    # which is the bind-mounted host $TMPDIR — readable after the session dies.
    for f in '"$TMPDIR"'/markov3-ood/logs/*.log; do
        [ -f "$f" ] && { echo "--- $f"; tail -15 "$f"; }
    done
    kill $SESS 2>/dev/null; sleep 2; kill -9 $SESS 2>/dev/null
' 2>&1 | tee "$WORK/test.log"
