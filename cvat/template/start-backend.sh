#!/bin/bash
# cvat backend — supervises the bundled service set on loopback, all on
# session-unique ports (sessions share the compute-node netns):
#   postgres redis kvrocks opa  +  cvat server supervisord (uvicorn),
#   cvat worker supervisord (rq workers + rqscheduler), session nginx,
#   frontend httpd:$BACKEND_PORT serving /opt/cvat-ui SPA + proxying
#   /api|/admin|/static|/django-rq|/git|/data|/documentation|/analytics|/av
#   to the session nginx.
# Everything else (OOD proxy, TLS apache, ready gate) is start-web.sh's job.
set -uo pipefail

STORE="${APP_STORE:?}"
RUN="${TMPDIR:-/tmp}/cvat"
LOGS="$RUN/logs"
mkdir -p "$LOGS" "$STORE"/{pgdata,redis,kvrocks,data,keys,logs,static}

export LD_LIBRARY_PATH="/opt/pgsql/lib:${LD_LIBRARY_PATH:-}"

# ---------- env the django settings read ----------
export CVAT_POSTGRES_DBNAME=cvat CVAT_POSTGRES_USER=cvat
export CVAT_POSTGRES_PASSWORD=cvatlocal
export CVAT_REDIS_INMEM_PASSWORD=""
export CVAT_REDIS_ONDISK_PASSWORD=""
export DJANGO_SECRET_KEY="${CVAT_SECRET:-cvat-ood-$(hostname)-secret}"
export SMOKESCREEN_ENABLED=0
# browser -> OOD rnode -> proxy.py -> TLS httpd -> frontend httpd -> nginx -> uvicorn
export CVAT_NUM_PROXIES=4
export NUMPROCS=${NUMPROCS:-2}
export CLICKHOUSE_HOST=127.0.0.1   # unused; analytics off
export DJANGO_SETTINGS_MODULE=cvat.settings.production
# django validates Host against ALLOWED_HOSTS (default localhost,127.0.0.1);
# through the OOD chain the forwarded Host is the compute node / web node.
export ALLOWED_HOSTS="*"
export PATH=/opt/venv/bin:$PATH
# /home/django is image-owned (uid 1000) and the SIF is immutable — django's
# writable home lives under TMPDIR instead. CVAT_BASE_DIR redirects every
# BASE_DIR/{static,data,keys,logs,events,share} path (settings mkdir them at
# import; /opt/cvat is read-only).
export HOME="$RUN/django-home"
export CVAT_BASE_DIR="$HOME"
mkdir -p "$HOME"

die(){ echo "[cvat] FATAL: $*" >&2; exit 1; }
note(){ echo "[cvat] $*"; }

wait_port(){ # host port secs
    for i in $(seq 1 "${3:-60}"); do
        (exec 3<>"/dev/tcp/$1/$2") 2>/dev/null && { exec 3>&- 3<&-; return 0; }
        sleep 1
    done
    return 1
}

pick_port(){ # a free loopback TCP port (small race, same as OOD find_port)
    /opt/venv/bin/python - <<'PY'
import socket
s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()
PY
}

# ---------- persistence: $HOME/<dirs> -> scratch ----------
for d in data keys logs static events share; do
    mkdir -p "$STORE/$d"
    ln -sfn "$STORE/$d" "$HOME/$d"
done

# ---------- session-unique service ports (sessions share the node netns) ----------
export CVAT_POSTGRES_HOST=127.0.0.1       CVAT_POSTGRES_PORT=$(pick_port)
export CVAT_REDIS_INMEM_HOST=127.0.0.1  CVAT_REDIS_INMEM_PORT=$(pick_port)
export CVAT_REDIS_ONDISK_HOST=127.0.0.1 CVAT_REDIS_ONDISK_PORT=$(pick_port)
export CVAT_OPA_URL="http://127.0.0.1:$(pick_port)"
NGINX_PORT=$(pick_port)
note "ports: pg=$CVAT_POSTGRES_PORT redis=$CVAT_REDIS_INMEM_PORT kvrocks=$CVAT_REDIS_ONDISK_PORT opa=${CVAT_OPA_URL##*:} nginx=$NGINX_PORT"

# ---------- postgres ----------
if [ ! -s "$STORE/pgdata/PG_VERSION" ]; then
    note "initdb -> $STORE/pgdata"
    /opt/pgsql/bin/initdb -D "$STORE/pgdata" -U cvat --auth=trust \
        >>"$LOGS/pg-initdb.log" 2>&1 || die "initdb failed"
    { echo "shared_buffers = 256MB"
      echo "unix_socket_directories = '$RUN'"
    } >> "$STORE/pgdata/postgresql.conf"
else
    sed -i "s|^unix_socket_directories.*|unix_socket_directories = '$RUN'|" \
        "$STORE/pgdata/postgresql.conf"
fi
/opt/pgsql/bin/pg_ctl -D "$STORE/pgdata" -l "$LOGS/postgres.log" \
    -o "-k $RUN -h 127.0.0.1 -p $CVAT_POSTGRES_PORT" start >>"$LOGS/pg.log" 2>&1 \
    || die "postgres start failed"
wait_port 127.0.0.1 "$CVAT_POSTGRES_PORT" 30 || die "postgres never came up"
/opt/pgsql/bin/psql -h 127.0.0.1 -p "$CVAT_POSTGRES_PORT" -U cvat -d postgres -tc \
    "SELECT 1 FROM pg_roles WHERE rolname='cvat'" | grep -q 1 || \
    /opt/pgsql/bin/createuser -h 127.0.0.1 -p "$CVAT_POSTGRES_PORT" -U cvat cvat
/opt/pgsql/bin/psql -h 127.0.0.1 -p "$CVAT_POSTGRES_PORT" -U cvat -d postgres -tc \
    "SELECT 1 FROM pg_database WHERE datname='cvat'" | grep -q 1 || \
    /opt/pgsql/bin/createdb -h 127.0.0.1 -p "$CVAT_POSTGRES_PORT" -U cvat -O cvat cvat
note "postgres up"

# ---------- redis (inmem) ----------
/opt/redis/bin/redis-server --bind 127.0.0.1 --port "$CVAT_REDIS_INMEM_PORT" \
    --dir "$STORE/redis" --save '' --appendonly no \
    --daemonize yes --logfile "$LOGS/redis.log" --pidfile "$RUN/redis.pid" \
    || die "redis start failed"
wait_port 127.0.0.1 "$CVAT_REDIS_INMEM_PORT" 20 || die "redis never came up"
note "redis up"

# ---------- kvrocks (ondisk) ----------
cat > "$RUN/kvrocks.conf" <<KV
bind 127.0.0.1
port $CVAT_REDIS_ONDISK_PORT
dir $STORE/kvrocks
daemonize yes
log-dir $LOGS
pidfile $RUN/kvrocks.pid
KV
/opt/kvrocks/bin/kvrocks -c "$RUN/kvrocks.conf" || die "kvrocks start failed"
wait_port 127.0.0.1 "$CVAT_REDIS_ONDISK_PORT" 20 || die "kvrocks never came up"
note "kvrocks up"

# ---------- opa (per-app policy dirs; upstream serves these as a bundle) ----------
OPA_RULES=$(find /opt/cvat/cvat/apps -type d -name rules)
opa run --server --addr "${CVAT_OPA_URL#http://}" --log-level error \
    $OPA_RULES >>"$LOGS/opa.log" 2>&1 &
wait_port 127.0.0.1 "${CVAT_OPA_URL##*:}" 30 || die "opa never came up"
note "opa up"

# ---------- cvat init (idempotent migrations) ----------
cd "$HOME"
note "running cvat init (django migrations)"
/opt/cvat/backend_entrypoint.sh init >>"$LOGS/cvat-init.log" 2>&1 \
    || die "cvat init failed — see $LOGS/cvat-init.log"
note "init done"

# static assets into the persistent store (idempotent; nginx aliases them)
if [ ! -f "$STORE/.static-collected" ]; then
    django-admin collectstatic --noinput >>"$LOGS/collectstatic.log" 2>&1 \
        && touch "$STORE/.static-collected" \
        || note "collectstatic failed — django statics may 404"
fi

# default superuser for first login (idempotent) — named after the real login
# user (OOD_USER; USER is the docker image's baked 'django').
CVAT_ADMIN="${OOD_USER:-${USER:-cvat}}"
if [ ! -f "$STORE/.admin-created" ]; then
    DJANGO_SUPERUSER_PASSWORD="${CVAT_ADMIN_PASSWORD:-cvat-admin-$CVAT_ADMIN}" \
        django-admin createsuperuser --no-input \
        --username "$CVAT_ADMIN" --email "$CVAT_ADMIN@cvat.local" \
        >>"$LOGS/cvat-admin.log" 2>&1 \
        && { echo "${CVAT_ADMIN_PASSWORD:-cvat-admin-$CVAT_ADMIN}" > "$STORE/.admin-created"
             note "created admin user '$CVAT_ADMIN' (password in $STORE/.admin-created)"; }
fi

# ---------- session supervisord configs ----------
# Image confs hardcode /tmp/supervisord/{sock,pid} and the uvicorn socket at
# /tmp/cvat/uvicorn.sock — both collide between the server+worker supervisords
# and between concurrent sessions. Regenerate them under $RUN instead.
SUP="$RUN/sup"
for c in server worker; do
    mkdir -p "$SUP/$c/reusable"
    sed "s|/tmp/supervisord|$SUP/$c|g" \
        /opt/cvat/supervisord/reusable/supervisord.conf \
        > "$SUP/$c/reusable/supervisord.conf"
    cp /opt/cvat/supervisord/reusable/{smokescreen,rqscheduler,clamav,nginx}.conf \
        "$SUP/$c/reusable/" 2>/dev/null || true
done
sed "s|unix:///tmp/cvat/uvicorn.sock|unix://$RUN/uvicorn.sock|" \
    /opt/cvat/supervisord/server.conf > "$SUP/server/server.conf"
cp /opt/cvat/supervisord/worker.conf "$SUP/worker/worker.conf"

# ---------- cvat server (uvicorn on session socket) ----------
export CVAT_SUPERVISORD_INCLUDES="reusable/smokescreen.conf "
export CVAT_POSTGRES_APPLICATION_NAME="cvat:server"
supervisord -c "$SUP/server/server.conf" >>"$LOGS/cvat-server.log" 2>&1 &
SERVER_PID=$!
sleep 5; kill -0 $SERVER_PID 2>/dev/null \
    || die "cvat server supervisord died — $LOGS/cvat-server.log"

# ---------- cvat workers (all queues, one supervisord) ----------
QUEUES="annotation chunks consensus export import quality_reports cleaning webhooks notifications"
export CVAT_QUEUES="$QUEUES" CVAT_RQWORKER_EXTRA_FLAGS=""
export CVAT_SUPERVISORD_INCLUDES="reusable/smokescreen.conf reusable/rqscheduler.conf "
export CVAT_POSTGRES_APPLICATION_NAME="cvat:worker:${QUEUES// /+}"
supervisord -c "$SUP/worker/worker.conf" >>"$LOGS/cvat-worker.log" 2>&1 &
WORKER_PID=$!
sleep 5; kill -0 $WORKER_PID 2>/dev/null \
    || die "cvat worker supervisord died — $LOGS/cvat-worker.log"

# ---------- session nginx : NGINX_PORT (UI/API hop -> uvicorn socket) ----------
sed -e "s|listen 8080;|listen 127.0.0.1:$NGINX_PORT;|" \
    -e "s|/home/django|$HOME|g" \
    -e "s|/tmp/nginx|$RUN/nginx|g" \
    -e "s|/tmp/cvat/uvicorn.sock|$RUN/uvicorn.sock|" \
    /opt/cvat/cvat/nginx.conf > "$RUN/nginx.conf"
nginx -c "$RUN/nginx.conf" -g "daemon off;" >>"$LOGS/nginx.log" 2>&1 &
NGINX_PID=$!
wait_port 127.0.0.1 "$NGINX_PORT" 20 \
    || die "cvat nginx never listened — $LOGS/nginx.log"
note "cvat server + workers up; nginx on $NGINX_PORT"

# ---------- frontend httpd : BACKEND_PORT ----------
cat > "$RUN/frontend.conf" <<'HCONF'
ServerRoot "/etc/httpd"
PidFile "RUNDIR/httpd.pid"
ErrorLog "RUNDIR/logs/frontend-error.log"
LogLevel warn
Listen 127.0.0.1:BACKENDPORT
ServerName 127.0.0.1
LoadModule mpm_event_module modules/mod_mpm_event.so
LoadModule unixd_module modules/mod_unixd.so
LoadModule authz_core_module modules/mod_authz_core.so
LoadModule dir_module modules/mod_dir.so
LoadModule mime_module modules/mod_mime.so
LoadModule log_config_module modules/mod_log_config.so
LoadModule proxy_module modules/mod_proxy.so
LoadModule proxy_http_module modules/mod_proxy_http.so
LoadModule headers_module modules/mod_headers.so
LoadModule alias_module modules/mod_alias.so
LoadModule env_module modules/mod_env.so
TypesConfig /etc/mime.types
AddType application/javascript .mjs .js
AddType application/wasm .wasm
DefaultType application/octet-stream

DocumentRoot "/opt/cvat-ui"
DirectoryIndex index.html
<Directory "/opt/cvat-ui">
    Require all granted
    FallbackResource /index.html
    Header always set Cross-Origin-Opener-Policy "same-origin"
    Header always set Cross-Origin-Embedder-Policy "credentialless"
    Header always set X-Frame-Options "deny"
    Header always set X-Content-Type-Options "nosniff"
</Directory>

ProxyPreserveHost On
ProxyTimeout 600
# The OOD TLS hop's rewrite-proxied request arrives with a duplicated Host
# ("h1, h2") — django rejects it as malformed before ALLOWED_HOSTS is even
# checked. Normalize to a single loopback host here. X-Forwarded-Host carries
# the same poison and takes precedence in django's get_host(), so drop it.
RequestHeader set Host "127.0.0.1"
RequestHeader unset X-Forwarded-Host
# API + django-served paths -> cvat nginx (uvicorn)
ProxyPassMatch "^/(api|admin|static|django-rq|git|data|documentation|analytics|av|opencv)(/.*)?$" \
    "http://127.0.0.1:NGINXPORT/$1$2"
HCONF
sed -i -e "s|RUNDIR|$RUN|g" -e "s|BACKENDPORT|$BACKEND_PORT|g" \
    -e "s|NGINXPORT|$NGINX_PORT|g" "$RUN/frontend.conf"
/usr/sbin/httpd -f "$RUN/frontend.conf" -k start \
    || die "frontend httpd failed — $LOGS/frontend-error.log"
wait_port 127.0.0.1 "$BACKEND_PORT" 15 || die "frontend httpd never listened"
note "frontend httpd up on $BACKEND_PORT; cvat nginx on $NGINX_PORT"

# ---------- watchdog: exit when cvat server dies ----------
while true; do
    kill -0 $SERVER_PID 2>/dev/null || die "cvat server exited"
    kill -0 $WORKER_PID 2>/dev/null || die "cvat worker exited"
    kill -0 $NGINX_PID 2>/dev/null || die "cvat nginx exited"
    FPID=$(cat "$RUN/httpd.pid" 2>/dev/null)
    [ -n "$FPID" ] && kill -0 "$FPID" 2>/dev/null || {
        /usr/sbin/httpd -f "$RUN/frontend.conf" -k start && note "frontend httpd restarted"
    }
    sleep 10
done
