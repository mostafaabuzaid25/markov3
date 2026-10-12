#!/usr/bin/env bash
# mkdocs backend — mkdocs serve on the session backend port (loopback).
set -euo pipefail

DOCS="${DOCS_DIR:-$HOME/ondemand/dev/markov3/docs/CWRU_HPC_Documentation_MDTest}"
[ -f "$DOCS/mkdocs.yml" ] || { echo "FATAL: no mkdocs.yml in $DOCS"; exit 1; }
cd "$DOCS"

echo "$(date): mkdocs serve $DOCS on 127.0.0.1:${BACKEND_PORT}"
exec /opt/envs/mkdocs/bin/mkdocs serve \
    --dev-addr "127.0.0.1:${BACKEND_PORT}" \
    --watch "$DOCS/docs" \
    --watch "$DOCS/hooks" \
    --watch "$DOCS/overrides" 2>&1
