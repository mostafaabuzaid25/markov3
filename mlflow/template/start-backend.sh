#!/bin/bash
# mlflow backend — mlruns.db is sqlite: live it on node-local $TMPDIR
# (NFS shm locks fail with 'locking protocol', crashed sessions leave
# poisoned -shm/-wal). Seeded from $APP_STORE/database at start;
# checkpointed back every 60s + on TERM via VACUUM INTO (clean
# rollback-mode files on scratch — never raw -wal/-shm copies).
# Artifacts stay directly on scratch — plain file writes, no locks.
export LD_PRELOAD="/opt/py311/lib/libstdc++.so.6${LD_PRELOAD:+:$LD_PRELOAD}"

STORE_DIR="$APP_STORE/database"
WORK_DIR="${TMPDIR:-/tmp}/markov3-ood/mlflow-db"
mkdir -p "$STORE_DIR" "$WORK_DIR" "$APP_STORE/artifacts"

sync_db() {
    /opt/envs/mlflow/bin/python3 - "$WORK_DIR" "$STORE_DIR" <<'PY' 2>/dev/null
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

cp -a "$STORE_DIR/." "$WORK_DIR/" 2>/dev/null || true
find "$WORK_DIR" -name '*-shm' -delete 2>/dev/null || true
( while :; do sleep 60; sync_db; done ) &

/opt/envs/mlflow/bin/mlflow server \
    --host 127.0.0.1 --port "$BACKEND_PORT" \
    --backend-store-uri "sqlite:///$WORK_DIR/mlruns.db" \
    --default-artifact-root "$APP_STORE/artifacts" &
MPID=$!
trap 'sync_db; kill $MPID 2>/dev/null' TERM INT
wait $MPID
RC=$?
sync_db
exit $RC
