#!/usr/bin/env bash
# cops backend: stdlib Python TLS proxy to the remote COPS service,
# bound to the loopback backend port (Apache TLS sits in front).
set -euo pipefail
export PORT="${BACKEND_PORT}"
export BIND_HOST="127.0.0.1"
export REMOTE_HOST="${REMOTE_HOST:-192.168.216.44}"
export REMOTE_PORT="${REMOTE_PORT:-443}"
exec python3 /opt/app/cops-proxy.py
