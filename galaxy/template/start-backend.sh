#!/bin/bash
# galaxy backend — galaxy.sqlite lives on node-local $TMPDIR (sqlite
# cannot take NFS cross-host locks; crashed sessions leave poisoned
# -shm/-wal). Seeded from $APP_STORE/data at start; checkpointed back
# every 60s + on TERM via VACUUM INTO (clean rollback-mode files on
# scratch — never raw -wal/-shm copies). Datasets stay on scratch —
# plain file writes, no locks.
export LD_PRELOAD="/opt/py311/lib/libstdc++.so.6${LD_PRELOAD:+:$LD_PRELOAD}"
GX=/opt/galaxy
WORK_DIR="${TMPDIR:-/tmp}/markov3-ood/galaxy-db"
mkdir -p "$APP_STORE"/{config,data,files,tool-data,job-working,tmp,tools} "$WORK_DIR"

# Seed: only the sqlite db (+ any prior sidecars) goes to tmpfs.
for f in "$APP_STORE/data/galaxy.sqlite"; do
    [ -f "$f" ] && cp "$f" "$WORK_DIR/" 2>/dev/null || true
done
find "$WORK_DIR" -name '*-shm' -o -name '*-wal' | xargs -r rm -f

sync_db() {
    /opt/py311/bin/python3 - "$WORK_DIR" "$APP_STORE/data" <<'PY' 2>/dev/null
import os, sqlite3, sys
src, dst = sys.argv[1], sys.argv[2]
db = os.path.join(src, 'galaxy.sqlite')
if os.path.exists(db):
    try:
        c = sqlite3.connect(db, timeout=30)
        c.execute('VACUUM INTO ?', (dst + '/galaxy.sqlite.tmp',))
        c.close()
        os.replace(dst + '/galaxy.sqlite.tmp', dst + '/galaxy.sqlite')
        for e in ('-wal', '-shm'):
            try: os.remove(dst + '/galaxy.sqlite' + e)
            except OSError: pass
    except Exception:
        pass
PY
}
( while :; do sleep 60; sync_db; done ) &

[ -f "$APP_STORE/config/tool_conf.xml" ] || \
    cp "$GX/config/tool_conf.xml.sample" "$APP_STORE/config/tool_conf.xml"
[ -f "$APP_STORE/config/shed_tool_conf.xml" ] || cat > "$APP_STORE/config/shed_tool_conf.xml" <<XML
<?xml version="1.0"?>
<toolbox tool_path="$APP_STORE/tools">
</toolbox>
XML
# Always rewrite galaxy.yml — the db path embeds this session's $TMPDIR,
# which is per-job and must not persist across sessions.
cat > "$APP_STORE/config/galaxy.yml" <<YML
galaxy:
  config_dir: "$APP_STORE/config"
  data_dir: "$APP_STORE/data"
  database_connection: "sqlite:///$WORK_DIR/galaxy.sqlite"
  file_path: "$APP_STORE/files"
  tool_data_path: "$APP_STORE/tool-data"
  job_working_directory: "$APP_STORE/job-working"
  new_file_path: "$APP_STORE/tmp"
  builds_file_path: "$GX/tool-data/shared/ucsc/builds.txt"
  len_file_path: "$GX/tool-data/shared/ucsc/chrom"
  tool_config_file: "$APP_STORE/config/tool_conf.xml"
  shed_tool_config_file: "$APP_STORE/config/shed_tool_conf.xml"
  shed_tool_data_path: "$APP_STORE/tool-data"
  manage_dependency_relationships: false
  conda_auto_install: false
  conda_auto_init: false
  use_tool_dependencies: false
  allow_user_creation: true
  allow_user_dataset_purge: true
  enable_tool_shed_check: false
  require_login: false
  session_duration: 0
  # Served under the OOD /node/<host>/<port> path — PROXY_STRIP_PREFIX=0
  # keeps the prefix on the wire so galaxy both routes and emits URLs
  # under it (absolute /static/... links would otherwise 404 → blank page).
  galaxy_url_prefix: "/node/${host}/${port}"
YML
export GALAXY_CONFIG_FILE="$APP_STORE/config/galaxy.yml"
export GALAXY_ROOT_DIR="$GX"
cd "$GX"

"$GX/.venv/bin/gunicorn" 'galaxy.webapps.galaxy.fast_factory:factory()' \
    --pythonpath "$GX/lib" -k galaxy.webapps.galaxy.workers.Worker \
    --bind "127.0.0.1:${BACKEND_PORT}" --workers 1 --timeout 300 &
GPID=$!
trap 'sync_db; kill $GPID 2>/dev/null' TERM INT
wait $GPID
RC=$?
sync_db
exit $RC
